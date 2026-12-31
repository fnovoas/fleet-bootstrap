#!/usr/bin/env bats
# Tests for healthcheck.sh. External commands are stubbed (see test_helper.bash).

load test_helper

# --- All checks pass ---

@test "all checks pass: exit 0 and a PASS summary" {
  run_healthcheck
  [ "$status" -eq 0 ]
  [[ $output == *"PASS disk:/ used=42% max=85%"* ]]
  [[ $output == *"PASS memory available=75% (1500/2000 MiB) min=10%"* ]]
  [[ $output == *"PASS service:ssh active"* ]]
  [[ $output == *"PASS service:nginx active"* ]]
  [[ $output == *"PASS dns:github.com getent=192.0.2.10 dig_answers=1"* ]]
  [[ $output == *"PASS ping:192.0.2.1 reachable count=1"* ]]
  [ "${lines[-1]}" = "RESULT: PASS (6/6)" ]
}

# --- Disk ---

@test "disk: usage above the threshold fails" {
  STUB_DF_PCT=95 run_healthcheck
  [ "$status" -eq 1 ]
  [[ $output == *"FAIL disk:/ used=95% max=85%"* ]]
  [ "${lines[-1]}" = "RESULT: FAIL (5/6)" ]
}

@test "disk: usage equal to the threshold passes" {
  STUB_DF_PCT=85 run_healthcheck
  [ "$status" -eq 0 ]
  [[ $output == *"PASS disk:/ used=85% max=85%"* ]]
}

@test "disk: a path that does not exist fails" {
  write_config 'DISK_MOUNTS="/ /does-not-exist"'
  run_healthcheck
  [ "$status" -eq 1 ]
  [[ $output == *"PASS disk:/ "* ]]
  [[ $output == *"FAIL disk:/does-not-exist path does not exist"* ]]
}

@test "disk: a df error fails the check" {
  STUB_DF_FAIL="df: cannot read table of mounted file systems" run_healthcheck
  [ "$status" -eq 1 ]
  [[ $output == *"FAIL disk:/ df failed: df: cannot read table of mounted file systems"* ]]
}

# --- Memory ---

@test "memory: available below the minimum fails" {
  STUB_MEM_AVAILABLE=100 run_healthcheck
  [ "$status" -eq 1 ]
  [[ $output == *"FAIL memory available=5% (100/2000 MiB) min=10%"* ]]
}

# --- Services ---

@test "service: an inactive unit fails and the others still pass" {
  STUB_SERVICES_DOWN=nginx run_healthcheck
  [ "$status" -eq 1 ]
  [[ $output == *"PASS service:ssh active"* ]]
  [[ $output == *"FAIL service:nginx state=inactive"* ]]
}

# --- DNS ---

@test "dns: getent failure fails the check" {
  STUB_GETENT_FAIL=github.com run_healthcheck
  [ "$status" -eq 1 ]
  [[ $output == *"FAIL dns:github.com getent hosts returned no address"* ]]
}

@test "dns: an empty dig answer fails the check" {
  STUB_DIG_EMPTY=github.com run_healthcheck
  [ "$status" -eq 1 ]
  [[ $output == *"FAIL dns:github.com dig returned no answer"* ]]
}

@test "dns: a dig timeout fails the check" {
  STUB_DIG_TIMEOUT=github.com run_healthcheck
  [ "$status" -eq 1 ]
  [[ $output == *"FAIL dns:github.com dig failed: ;; connection timed out"* ]]
}

@test "dns: DNS_SERVER is passed to dig" {
  write_config 'DNS_SERVER="192.0.2.53"'
  run_healthcheck
  [ "$status" -eq 0 ]
  grep -q -- '@192.0.2.53 github.com' "$STUB_LOG_DIR/dig.args"
}

# --- Ping ---

@test "ping: an unreachable target fails the check" {
  STUB_PING_FAIL=192.0.2.1 run_healthcheck
  [ "$status" -eq 1 ]
  [[ $output == *"FAIL ping:192.0.2.1 unreachable count=1 timeout=1s"* ]]
}

# --- Several failures ---

@test "every check runs even after earlier ones fail" {
  STUB_DF_PCT=99 STUB_MEM_AVAILABLE=1 STUB_SERVICES_DOWN="ssh nginx" \
    STUB_DIG_EMPTY=github.com STUB_PING_FAIL=192.0.2.1 run_healthcheck
  [ "$status" -eq 1 ]
  [ "$(grep -c '^FAIL ' <<<"$output")" -eq 6 ]
  [ "${lines[-1]}" = "RESULT: FAIL (0/6)" ]
}

# --- Configuration ---

@test "config: an explicit file that does not exist exits 2" {
  run bash "$HEALTHCHECK" -c "$BATS_TEST_TMPDIR/missing.conf"
  [ "$status" -eq 2 ]
  [[ $output == *"cannot read config file"* ]]
}

@test "config: an unknown key exits 2" {
  write_config 'DISK_MAX=90'
  run_healthcheck
  [ "$status" -eq 2 ]
  [[ $output == *"unknown setting: DISK_MAX"* ]]
}

@test "config: a non-integer threshold exits 2" {
  write_config 'DISK_MAX_USED_PCT=high'
  run_healthcheck
  [ "$status" -eq 2 ]
  [[ $output == *"DISK_MAX_USED_PCT must be an integer"* ]]
}

@test "config: a percentage above 100 exits 2" {
  write_config 'MEM_MIN_AVAILABLE_PCT=101'
  run_healthcheck
  [ "$status" -eq 2 ]
  [[ $output == *"MEM_MIN_AVAILABLE_PCT must be between 0 and 100"* ]]
}

@test "config: a zero ping count exits 2" {
  write_config 'PING_COUNT=0'
  run_healthcheck
  [ "$status" -eq 2 ]
}

@test "config: a relative disk path exits 2" {
  write_config 'DISK_MOUNTS="var"'
  run_healthcheck
  [ "$status" -eq 2 ]
  [[ $output == *"DISK_MOUNTS has an invalid entry: 'var'"* ]]
}

@test "config: a line that is not KEY=value exits 2" {
  write_config 'this is not valid'
  run_healthcheck
  [ "$status" -eq 2 ]
  [[ $output == *"expected KEY=value"* ]]
}

@test "config: the file is parsed, never executed" {
  local marker="$BATS_TEST_TMPDIR/executed"
  write_config "SERVICES=\"\$(touch $marker)\""
  run_healthcheck
  [ "$status" -eq 2 ]
  [ ! -e "$marker" ]
}

@test "config: leading zeros are read as decimal" {
  write_config 'DISK_MAX_USED_PCT=090'
  STUB_DF_PCT=89 run_healthcheck
  [ "$status" -eq 0 ]
  [[ $output == *"PASS disk:/ used=89% max=90%"* ]]
}

@test "config: quotes and trailing comments are accepted" {
  write_config "SERVICES='ssh'   # single quotes" 'PING_COUNT=3 # unquoted'
  run_healthcheck
  [ "$status" -eq 0 ]
  [[ $output == *"reachable count=3"* ]]
  [[ $output != *"service:nginx"* ]]
}

@test "config: the shipped example file is valid" {
  run bash "$HEALTHCHECK" -c "${BATS_TEST_DIRNAME}/../healthcheck.conf.example" -q
  [ "$status" -ne 2 ]
  [[ ${lines[-1]} == "RESULT: "* ]]
}

# --- JSON output ---

@test "json: output is valid JSON with the expected fields" {
  run_healthcheck --json
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | python3 -m json.tool >/dev/null
  run python3 -c '
import json, sys
d = json.loads(sys.argv[1])
assert d["status"] == "PASS", d
assert d["summary"] == {"total": 6, "passed": 6, "failed": 0}, d
assert d["version"] == "0.0.0-dev", d
assert d["checks"][0] == {"name": "disk:/", "status": "PASS", "detail": "used=42% max=85%"}, d
assert d["timestamp"].endswith("Z"), d
' "$output"
  [ "$status" -eq 0 ]
}

@test "json: a failure is reported with status FAIL and exit 1" {
  STUB_SERVICES_DOWN=nginx run_healthcheck --json
  [ "$status" -eq 1 ]
  run python3 -c '
import json, sys
d = json.loads(sys.argv[1])
assert d["status"] == "FAIL", d
assert d["summary"]["failed"] == 1, d
' "$output"
  [ "$status" -eq 0 ]
}

@test "json: quotes, backslashes and tabs in details are escaped" {
  STUB_DF_FAIL=$'df: "weird\\path"\tmount' run_healthcheck --json
  [ "$status" -eq 1 ]
  run python3 -c '
import json, sys
d = json.loads(sys.argv[1])
assert d["checks"][0]["detail"] == "df failed: df: \"weird\\path\"\tmount", d["checks"][0]
' "$output"
  [ "$status" -eq 0 ]
}

# --- Output options ---

@test "-q prints only the summary line" {
  STUB_SERVICES_DOWN=nginx run_healthcheck -q
  [ "$status" -eq 1 ]
  [ "${#lines[@]}" -eq 1 ]
  [ "$output" = "RESULT: FAIL (5/6)" ]
}

@test "-o also writes the full result to a file" {
  local out="$BATS_TEST_TMPDIR/result.txt"
  run_healthcheck -q -o "$out"
  [ "$status" -eq 0 ]
  [ "$output" = "RESULT: PASS (6/6)" ]
  grep -q '^PASS memory ' "$out"
  [ "$(tail -n 1 "$out")" = "RESULT: PASS (6/6)" ]
}

@test "-o with --json writes JSON to the file" {
  local out="$BATS_TEST_TMPDIR/result.json"
  run_healthcheck --json -o "$out"
  [ "$status" -eq 0 ]
  python3 -m json.tool "$out" >/dev/null
}

@test "-o to a path that cannot be written exits 2" {
  run_healthcheck -o "$BATS_TEST_TMPDIR/no/such/dir/result.txt"
  [ "$status" -eq 2 ]
  [[ $output == *"cannot write output file"* ]]
}

# --- CLI ---

@test "-V prints the version" {
  run bash "$HEALTHCHECK" -V
  [ "$status" -eq 0 ]
  [ "$output" = "fleet-healthcheck 0.0.0-dev" ]
}

@test "-h prints the usage and exits 0" {
  run bash "$HEALTHCHECK" -h
  [ "$status" -eq 0 ]
  [[ ${lines[0]} == "Usage: fleet-healthcheck "* ]]
}

@test "an unknown option exits 2" {
  run bash "$HEALTHCHECK" --bogus
  [ "$status" -eq 2 ]
  [[ $output == *"unknown option: --bogus"* ]]
}

@test "an option missing its argument exits 2" {
  run bash "$HEALTHCHECK" -c
  [ "$status" -eq 2 ]
  [[ $output == *"option -c requires a file"* ]]
}

# --- Dependencies ---

@test "a missing required command exits 3" {
  local bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$bin"
  local cmd
  for cmd in df free systemctl getent ping; do
    ln -s "$STUB_DIR/$cmd" "$bin/$cmd"
  done
  ln -s "$(command -v date)" "$bin/date"
  PATH="$bin" run "$(command -v bash)" "$HEALTHCHECK" -c "$CONFIG"
  [ "$status" -eq 3 ]
  [[ $output == *"missing required command(s): dig"* ]]
}

@test "dig and ping are not required when no DNS or ping checks are configured" {
  local bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$bin"
  local cmd
  for cmd in df free systemctl; do
    ln -s "$STUB_DIR/$cmd" "$bin/$cmd"
  done
  ln -s "$(command -v date)" "$bin/date"
  ln -s "$(command -v bash)" "$bin/bash"
  write_config 'DNS_NAMES=""' 'PING_TARGETS=""'
  PATH="$bin" run "$(command -v bash)" "$HEALTHCHECK" -c "$CONFIG"
  [ "$status" -eq 0 ]
  [ "${lines[-1]}" = "RESULT: PASS (4/4)" ]
}
