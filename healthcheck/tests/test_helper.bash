# Shared setup for the healthcheck.sh tests.
#
# Every external command the script runs (df, free, systemctl, getent, dig,
# ping) is replaced by a stub in a temporary directory placed first in PATH.
# The stubs are controlled with STUB_* environment variables:
#
#   STUB_DF_PCT          disk usage percentage reported by df (default 42)
#   STUB_DF_FAIL         message df prints to stderr before exiting 1
#   STUB_MEM_TOTAL       total memory in MiB reported by free (default 2000)
#   STUB_MEM_AVAILABLE   available memory in MiB reported by free (default 1500)
#   STUB_SERVICES_DOWN   space-separated units systemctl reports as inactive
#   STUB_GETENT_FAIL     space-separated names getent cannot resolve
#   STUB_DIG_EMPTY       space-separated names dig returns no answer for
#   STUB_DIG_TIMEOUT     space-separated names dig times out on
#   STUB_PING_FAIL       space-separated targets ping cannot reach
#
# dig writes its arguments to $STUB_LOG_DIR/dig.args for inspection.

# The stub bodies below are single-quoted on purpose: they are written to the
# stub files literally and expanded when the stubs run.
# shellcheck disable=SC2016

HEALTHCHECK="${BATS_TEST_DIRNAME}/../healthcheck.sh"

# Return success if word $1 is in the space-separated list $2.
_in_list_snippet='in_list() { local w; for w in $2; do [[ $w == "$1" ]] && return 0; done; return 1; }'

write_stub() {
  local name=$1 body=$2
  printf '#!/usr/bin/env bash\n%s\n%s\n' "$_in_list_snippet" "$body" >"$STUB_DIR/$name"
  chmod +x "$STUB_DIR/$name"
}

setup() {
  STUB_DIR="$BATS_TEST_TMPDIR/stubs"
  STUB_LOG_DIR="$BATS_TEST_TMPDIR/logs"
  CONFIG="$BATS_TEST_TMPDIR/healthcheck.conf"
  mkdir -p "$STUB_DIR" "$STUB_LOG_DIR"
  export STUB_LOG_DIR

  write_stub df '
if [[ -n ${STUB_DF_FAIL:-} ]]; then
  printf "%s\n" "$STUB_DF_FAIL" >&2
  exit 1
fi
mount=${!#}
printf "Use%% Mounted on\n%3s%% %s\n" "${STUB_DF_PCT:-42}" "$mount"'

  write_stub free '
total=${STUB_MEM_TOTAL:-2000}
available=${STUB_MEM_AVAILABLE:-1500}
printf "               total        used        free      shared  buff/cache   available\n"
printf "Mem:    %12s %11s %11s %11s %11s %11s\n" "$total" 300 200 10 500 "$available"
printf "Swap:   %12s %11s %11s\n" 0 0 0'

  write_stub systemctl '
unit=${!#}
if in_list "$unit" "${STUB_SERVICES_DOWN:-}"; then
  [[ " $* " == *" --quiet "* ]] || echo inactive
  exit 3
fi
[[ " $* " == *" --quiet "* ]] || echo active
exit 0'

  write_stub getent '
name=${!#}
in_list "$name" "${STUB_GETENT_FAIL:-}" && exit 2
printf "192.0.2.10      %s\n" "$name"'

  write_stub dig '
printf "%s\n" "$*" >>"$STUB_LOG_DIR/dig.args"
name=${!#}
in_list "$name" "${STUB_DIG_EMPTY:-}" && exit 0
if in_list "$name" "${STUB_DIG_TIMEOUT:-}"; then
  echo ";; connection timed out; no servers could be reached"
  exit 9
fi
echo 192.0.2.10'

  write_stub ping '
target=${!#}
in_list "$target" "${STUB_PING_FAIL:-}" && exit 1
exit 0'

  PATH="$STUB_DIR:$PATH"
  # shellcheck disable=SC2119
  write_config
}

# Write the test configuration. Extra KEY=value lines passed as arguments are
# appended and override the defaults below. Called without arguments from setup.
# shellcheck disable=SC2120
write_config() {
  {
    echo 'DISK_MOUNTS="/"'
    echo 'DISK_MAX_USED_PCT=85'
    echo 'MEM_MIN_AVAILABLE_PCT=10'
    echo 'SERVICES="ssh nginx"'
    echo 'DNS_NAMES="github.com"'
    echo 'DNS_SERVER=""'
    echo 'PING_TARGETS="192.0.2.1"'
    echo 'PING_COUNT=1'
    echo 'PING_TIMEOUT=1'
    local line
    for line in "$@"; do echo "$line"; done
  } >"$CONFIG"
}

run_healthcheck() {
  run bash "$HEALTHCHECK" -c "$CONFIG" "$@"
}
