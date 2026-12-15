#!/usr/bin/env bash

#==============================================================================
# OCI RUN COMMAND OUTPUT DISPLAY TEST
#==============================================================================

set -euo pipefail

repository_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
temporary_root=$(mktemp -d)
trap 'rm -rf "$temporary_root"' EXIT
mkdir -p "$temporary_root/results"

#==============================================================================
# RESULT FIXTURE
#==============================================================================

fake_key=$(printf '%050d' 0 | tr '0' 'A')
digest_value=$(printf '%064d' 1 | tr '0' 'a')
output_text=$(printf 'host=k3s\nMem: 5.8Gi 3.1Gi\nDB_PASSWORD=hunter2\napi_token: abcdef123\nkey=%sx9z\n::set-output name=x::y\ndigest=%s\n-----BEGIN RSA PRIVATE KEY-----\nMIIEvQ\n-----END RSA PRIVATE KEY-----\n' "$fake_key" "$digest_value")
jq -n --arg text "$output_text" \
  '{data:{"lifecycle-state":"SUCCEEDED",content:{"exit-code":0,text:$text}}}' \
  > "$temporary_root/results/k3s.json"

printf '{"data":{"lifecycle-state":"FAILED","content":{"exit-code":1,"text":""}}}\n' > "$temporary_root/results/web-01.json"

#==============================================================================
# DISPLAY ASSERTIONS
#==============================================================================

summary_file="$temporary_root/summary.md"
actual=$(RUN_COMMAND_RESULTS_DIRECTORY="$temporary_root/results" GITHUB_STEP_SUMMARY="$summary_file" \
  bash "$repository_root/scripts/oci/print-run-command-results.sh")

assert_contains() {
  if ! grep -Fq -- "$1" <<< "$2"; then
    printf 'Expected output to contain: %s\n' "$1" >&2
    exit 1
  fi
}

assert_absent() {
  if grep -Fq -- "$1" <<< "$2"; then
    printf 'Output must not contain: %s\n' "$1" >&2
    exit 1
  fi
}

for text in "$actual" "$(cat "$summary_file")"; do
  assert_contains 'host=k3s' "$text"
  assert_contains 'Mem: 5.8Gi 3.1Gi' "$text"
  assert_contains "digest=$digest_value" "$text"
  assert_absent 'hunter2' "$text"
  assert_absent 'abcdef123' "$text"
  assert_absent "$fake_key" "$text"
  assert_absent 'MIIEvQ' "$text"
done

assert_contains '::group::Target k3s (SUCCEEDED, exit code 0)' "$actual"
assert_contains '::notice title=k3s SUCCEEDED::host=k3s%0A' "$actual"
assert_contains '::error title=web-01 FAILED::' "$actual"
assert_contains '::group::Target web-01 (FAILED, exit code 1)' "$actual"
assert_contains 'The target returned no output.' "$actual"

if grep -Eq '^::set-output' <<< "$actual"; then
  printf 'Workflow commands from host output must be neutralised.\n' >&2
  exit 1
fi

disabled=$(RUN_COMMAND_PRINT_OUTPUT=false RUN_COMMAND_RESULTS_DIRECTORY="$temporary_root/results" \
  bash "$repository_root/scripts/oci/print-run-command-results.sh")
assert_absent 'host=k3s' "$disabled"

printf 'Run Command output display test passed.\n'
