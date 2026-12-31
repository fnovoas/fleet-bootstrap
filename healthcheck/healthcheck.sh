#!/usr/bin/env bash
# fleet-healthcheck: pass/fail checks for disk, memory, services, DNS and network.
#
# Exit codes:
#   0  every check passed
#   1  at least one check failed
#   2  invalid usage or configuration
#   3  a required command is missing
#
# No `set -e`: every check must run even after an earlier one fails.
set -uo pipefail

# Parse command output in a predictable format, whatever the system locale.
export LC_ALL=C

readonly PROG="fleet-healthcheck"
# Replaced with the package version at build time.
VERSION="@VERSION@"
if [[ $VERSION == "@""VERSION@" ]]; then
  VERSION="0.0.0-dev"
fi
readonly VERSION
readonly DEFAULT_CONFIG="/etc/fleet-healthcheck/healthcheck.conf"

# --- Configuration defaults (overridden by the config file) ---
DISK_MOUNTS="/"
DISK_MAX_USED_PCT=85
MEM_MIN_AVAILABLE_PCT=10
SERVICES="ssh"
DNS_NAMES="github.com ubuntu.com"
DNS_SERVER=""
PING_TARGETS="1.1.1.1"
PING_COUNT=2
PING_TIMEOUT=2

readonly CONFIG_KEYS=(DISK_MOUNTS DISK_MAX_USED_PCT MEM_MIN_AVAILABLE_PCT SERVICES
  DNS_NAMES DNS_SERVER PING_TARGETS PING_COUNT PING_TIMEOUT)

# --- Results ---
CHECK_NAMES=()
CHECK_STATUSES=()
CHECK_DETAILS=()
PASSED=0
FAILED=0

usage() {
  cat <<EOF
Usage: $PROG [-c FILE] [--json] [-o FILE] [-q] [-V] [-h]

Run host health checks and report PASS/FAIL for each one.

  -c FILE   configuration file (default: $DEFAULT_CONFIG)
  --json    print the result as JSON instead of text
  -o FILE   also write the result to FILE
  -q        quiet: print only the summary line (text output only)
  -V        print the version and exit
  -h        show this help and exit

Exit codes: 0 all checks passed, 1 a check failed,
            2 invalid usage or configuration, 3 a required command is missing.
EOF
}

die() {
  local code=$1
  shift
  printf '%s: %s\n' "$PROG" "$*" >&2
  exit "$code"
}

is_known_key() {
  local key=$1 known
  for known in "${CONFIG_KEYS[@]}"; do
    [[ $key == "$known" ]] && return 0
  done
  return 1
}

# Read KEY=value lines without executing the file. Values may be unquoted
# (no spaces) or wrapped in single or double quotes. Full-line and trailing
# comments are allowed.
load_config() {
  local file=$1 line key value lineno=0
  local re_dq='^[[:space:]]*([A-Z_]+)="([^"]*)"[[:space:]]*(#.*)?$'
  local re_sq="^[[:space:]]*([A-Z_]+)='([^']*)'[[:space:]]*(#.*)?\$"
  local re_uq='^[[:space:]]*([A-Z_]+)=([^[:space:]#"'"'"']*)[[:space:]]*(#.*)?$'

  [[ -r $file ]] || die 2 "cannot read config file: $file"

  while IFS= read -r line || [[ -n $line ]]; do
    lineno=$((lineno + 1))
    [[ $line =~ ^[[:space:]]*(#.*)?$ ]] && continue
    if [[ $line =~ $re_dq || $line =~ $re_sq || $line =~ $re_uq ]]; then
      key=${BASH_REMATCH[1]}
      value=${BASH_REMATCH[2]}
    else
      die 2 "$file:$lineno: expected KEY=value, got: $line"
    fi
    is_known_key "$key" || die 2 "$file:$lineno: unknown setting: $key"
    printf -v "$key" '%s' "$value"
  done <"$file"
}

require_int_range() {
  local name=$1 value=$2 min=$3 max=$4
  [[ $value =~ ^[0-9]+$ ]] || die 2 "$name must be an integer, got: '$value'"
  ((10#$value >= min && 10#$value <= max)) ||
    die 2 "$name must be between $min and $max, got: $value"
  # Normalize, so a value such as 085 is not read as octal later on.
  printf -v "$name" '%d' "$((10#$value))"
}

require_words() {
  local name=$1 pattern=$2 value=$3 word
  for word in $value; do
    [[ $word =~ $pattern ]] || die 2 "$name has an invalid entry: '$word'"
  done
}

validate_config() {
  local re_name='^[A-Za-z0-9][A-Za-z0-9._:-]*$'
  require_int_range DISK_MAX_USED_PCT "$DISK_MAX_USED_PCT" 0 100
  require_int_range MEM_MIN_AVAILABLE_PCT "$MEM_MIN_AVAILABLE_PCT" 0 100
  require_int_range PING_COUNT "$PING_COUNT" 1 100
  require_int_range PING_TIMEOUT "$PING_TIMEOUT" 1 60
  require_words DISK_MOUNTS '^/[^[:space:]]*$' "$DISK_MOUNTS"
  require_words SERVICES '^[A-Za-z0-9][A-Za-z0-9@._:-]*$' "$SERVICES"
  require_words DNS_NAMES "$re_name" "$DNS_NAMES"
  require_words DNS_SERVER "$re_name" "$DNS_SERVER"
  require_words PING_TARGETS "$re_name" "$PING_TARGETS"
  local servers
  read -ra servers <<<"$DNS_SERVER"
  ((${#servers[@]} <= 1)) || die 2 "DNS_SERVER accepts a single server, got: '$DNS_SERVER'"
}

# Fail with exit code 3 if a command needed by the configured checks is missing.
check_dependencies() {
  local cmd missing=()
  local needed=(date)
  [[ -n $DISK_MOUNTS ]] && needed+=(df)
  needed+=(free)
  [[ -n $SERVICES ]] && needed+=(systemctl)
  [[ -n $DNS_NAMES ]] && needed+=(getent dig)
  [[ -n $PING_TARGETS ]] && needed+=(ping)
  for cmd in "${needed[@]}"; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done
  ((${#missing[@]} == 0)) || die 3 "missing required command(s): ${missing[*]}"
}

record() {
  local status=$1 name=$2 detail=$3
  CHECK_NAMES+=("$name")
  CHECK_STATUSES+=("$status")
  CHECK_DETAILS+=("$detail")
  if [[ $status == PASS ]]; then
    PASSED=$((PASSED + 1))
  else
    FAILED=$((FAILED + 1))
  fi
}

check_disk() {
  local mount=$1 out pcent="" target="" used
  if [[ ! -e $mount ]]; then
    record FAIL "disk:$mount" "path does not exist"
    return
  fi
  if ! out=$(df --output=pcent,target -- "$mount" 2>&1); then
    record FAIL "disk:$mount" "df failed: ${out//$'\n'/ }"
    return
  fi
  # The last line holds the values (the first one is the header).
  local line last=""
  while IFS= read -r line; do last=$line; done <<<"$out"
  read -r pcent target <<<"$last"
  used=${pcent%\%}
  if [[ ! $used =~ ^[0-9]+$ ]]; then
    record FAIL "disk:$mount" "cannot parse df output: ${out//$'\n'/ }"
    return
  fi
  local detail="used=${used}% max=${DISK_MAX_USED_PCT}%"
  [[ $target != "$mount" ]] && detail+=" fs=$target"
  if ((used > DISK_MAX_USED_PCT)); then
    record FAIL "disk:$mount" "$detail"
  else
    record PASS "disk:$mount" "$detail"
  fi
}

check_memory() {
  local out label="" total="" available="" pct
  if ! out=$(free -m 2>&1); then
    record FAIL memory "free failed: ${out//$'\n'/ }"
    return
  fi
  # Columns of the "Mem:" line: total used free shared buff/cache available
  local line
  while IFS= read -r line; do
    if [[ $line == Mem:* ]]; then
      read -r label total _ _ _ _ available <<<"$line"
      break
    fi
  done <<<"$out"
  if [[ ${label:-} != "Mem:" || ! ${total:-} =~ ^[0-9]+$ || ! ${available:-} =~ ^[0-9]+$ ]] ||
    ((total == 0)); then
    record FAIL memory "cannot parse free output"
    return
  fi
  pct=$((available * 100 / total))
  local detail="available=${pct}% (${available}/${total} MiB) min=${MEM_MIN_AVAILABLE_PCT}%"
  if ((pct < MEM_MIN_AVAILABLE_PCT)); then
    record FAIL memory "$detail"
  else
    record PASS memory "$detail"
  fi
}

check_service() {
  local name=$1
  if systemctl is-active --quiet -- "$name" 2>/dev/null; then
    record PASS "service:$name" "active"
  else
    local state
    state=$(systemctl is-active -- "$name" 2>/dev/null)
    record FAIL "service:$name" "state=${state:-unknown}"
  fi
}

check_dns() {
  local name=$1 getent_out dig_out ip line answers=0
  local dig_args=(+short +time=2 +tries=1)
  [[ -n $DNS_SERVER ]] && dig_args+=("@$DNS_SERVER")

  if ! getent_out=$(getent hosts -- "$name" 2>/dev/null) || [[ -z $getent_out ]]; then
    record FAIL "dns:$name" "getent hosts returned no address"
    return
  fi
  read -r ip _ <<<"$getent_out"

  if ! dig_out=$(dig "${dig_args[@]}" "$name" 2>&1); then
    record FAIL "dns:$name" "dig failed: ${dig_out//$'\n'/ }"
    return
  fi
  # dig +short prints error comments starting with ';;' (for example on timeout).
  while IFS= read -r line; do
    [[ -n $line && $line != ';;'* ]] && answers=$((answers + 1))
  done <<<"$dig_out"
  if ((answers == 0)); then
    record FAIL "dns:$name" "dig${DNS_SERVER:+ @$DNS_SERVER} returned no answer"
    return
  fi
  record PASS "dns:$name" "getent=$ip dig_answers=$answers"
}

check_ping() {
  local target=$1
  if ping -q -c "$PING_COUNT" -W "$PING_TIMEOUT" -- "$target" >/dev/null 2>&1; then
    record PASS "ping:$target" "reachable count=$PING_COUNT"
  else
    record FAIL "ping:$target" "unreachable count=$PING_COUNT timeout=${PING_TIMEOUT}s"
  fi
}

run_checks() {
  local item
  for item in $DISK_MOUNTS; do check_disk "$item"; done
  check_memory
  for item in $SERVICES; do check_service "$item"; done
  for item in $DNS_NAMES; do check_dns "$item"; done
  for item in $PING_TARGETS; do check_ping "$item"; done
}

overall_status() {
  if ((FAILED == 0)); then echo PASS; else echo FAIL; fi
}

json_escape() {
  local s=$1
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\r'/\\r}
  s=${s//$'\t'/\\t}
  # Drop any other control characters, which JSON does not allow unescaped.
  printf '%s' "${s//[$'\x01'-$'\x1f']/}"
}

render_text() {
  local quiet=$1 i
  if [[ $quiet != true ]]; then
    for i in "${!CHECK_NAMES[@]}"; do
      printf '%s %s %s\n' "${CHECK_STATUSES[i]}" "${CHECK_NAMES[i]}" "${CHECK_DETAILS[i]}"
    done
  fi
  printf 'RESULT: %s (%d/%d)\n' "$(overall_status)" "$PASSED" "$((PASSED + FAILED))"
}

render_json() {
  local i sep="" host timestamp
  host=${HOSTNAME:-$(uname -n)}
  timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  printf '{"host":"%s","version":"%s","timestamp":"%s","status":"%s",' \
    "$(json_escape "$host")" "$(json_escape "$VERSION")" "$timestamp" "$(overall_status)"
  printf '"summary":{"total":%d,"passed":%d,"failed":%d},"checks":[' \
    "$((PASSED + FAILED))" "$PASSED" "$FAILED"
  for i in "${!CHECK_NAMES[@]}"; do
    printf '%s{"name":"%s","status":"%s","detail":"%s"}' "$sep" \
      "$(json_escape "${CHECK_NAMES[i]}")" "${CHECK_STATUSES[i]}" \
      "$(json_escape "${CHECK_DETAILS[i]}")"
    sep=","
  done
  printf ']}\n'
}

main() {
  local config="" json=false quiet=false output=""

  while (($# > 0)); do
    case $1 in
      -c)
        (($# >= 2)) || die 2 "option -c requires a file"
        config=$2
        shift 2
        ;;
      -o)
        (($# >= 2)) || die 2 "option -o requires a file"
        output=$2
        shift 2
        ;;
      --json) json=true; shift ;;
      -q) quiet=true; shift ;;
      -V) printf '%s %s\n' "$PROG" "$VERSION"; exit 0 ;;
      -h | --help) usage; exit 0 ;;
      *) usage >&2; die 2 "unknown option: $1" ;;
    esac
  done

  # An explicit -c file must exist; the default file is optional.
  if [[ -n $config ]]; then
    load_config "$config"
  elif [[ -e $DEFAULT_CONFIG ]]; then
    load_config "$DEFAULT_CONFIG"
  fi
  validate_config
  check_dependencies
  run_checks

  local result
  if [[ $json == true ]]; then
    result=$(render_json)
    printf '%s\n' "$result"
  else
    result=$(render_text false)
    if [[ $quiet == true ]]; then
      render_text true
    else
      printf '%s\n' "$result"
    fi
  fi

  if [[ -n $output ]]; then
    printf '%s\n' "$result" >"$output" || die 2 "cannot write output file: $output"
  fi

  ((FAILED == 0))
}

main "$@"
