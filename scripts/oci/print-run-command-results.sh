#!/usr/bin/env bash

#==============================================================================
# OCI RUN COMMAND RESULT DISPLAY
#==============================================================================

set -euo pipefail

: "${RUN_COMMAND_RESULTS_DIRECTORY:?RUN_COMMAND_RESULTS_DIRECTORY is required}"

if [[ "${RUN_COMMAND_PRINT_OUTPUT:-true}" != "true" ]]; then
  printf 'Result display is disabled for this run.\n'
  exit 0
fi

if [[ ! -d "$RUN_COMMAND_RESULTS_DIRECTORY" ]]; then
  printf 'No Run Command results were produced.\n'
  exit 0
fi

#==============================================================================
# OUTPUT SANITISATION
#==============================================================================

redact_output() {
  perl -0pe '
    s/-----BEGIN [A-Z ]*PRIVATE KEY-----.*?-----END [A-Z ]*PRIVATE KEY-----/[REDACTED PRIVATE KEY]/gs;
    s/\b([A-Za-z0-9_.-]*(?:password|passwd|secret|token|api[_-]?key|authorization|credential)[A-Za-z0-9_.-]*)(\s*[:=]\s*)(?:Bearer\s+)?\S+/${1}${2}[REDACTED]/gi;
    s/\b(Bearer)\s+[A-Za-z0-9._~+\/=-]{8,}/${1} [REDACTED]/gi;
    s/(?<![A-Za-z0-9+\/_-])(?![0-9a-f]{40,}(?![A-Za-z0-9+\/_-]))(?=[A-Za-z0-9+\/_-]*[A-Z])(?=[A-Za-z0-9+\/_-]*[a-z])(?=[A-Za-z0-9+\/_-]*[0-9])[A-Za-z0-9+\/_-]{40,}={0,2}/[REDACTED]/g;
  ' | sed -e 's/^/  /'
}

result_count=0
while IFS= read -r -d '' result_file; do
  target_name=$(basename "$result_file" .json)
  lifecycle_state=$(jq -r '.data."lifecycle-state" // "UNKNOWN"' "$result_file")
  exit_code=$(jq -r '.data.content."exit-code" // "unknown"' "$result_file")
  command_output=$(jq -r '.data.content.text // ""' "$result_file")

  printf '::group::Target %s (%s, exit code %s)\n' "$target_name" "$lifecycle_state" "$exit_code"
  if [[ -z "$command_output" ]]; then
    printf '  The target returned no output.\n'
  else
    redact_output <<< "$command_output"
  fi
  if [[ "$command_output" == *$'\n...' ]]; then
    printf '  Output was truncated by OCI Run Command at 1,024 characters.\n'
  fi
  printf '::endgroup::\n'

  annotation_level=notice
  [[ "$lifecycle_state" == "SUCCEEDED" ]] || annotation_level=error
  annotation_text=$(redact_output <<< "$command_output" | sed -e 's/^  //' | head -c 3000 \
    | sed -e 's/%/%25/g' -e 's/\r/%0D/g' | awk 'BEGIN { ORS = "%0A" } { print }')
  printf '::%s title=%s %s::%s\n' "$annotation_level" "$target_name" "$lifecycle_state" "$annotation_text"

  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    {
      printf '### %s (%s)\n\n```text\n' "$target_name" "$lifecycle_state"
      redact_output <<< "$command_output" | sed -e 's/^  //'
      printf '```\n\n'
    } >> "$GITHUB_STEP_SUMMARY"
  fi
  result_count=$((result_count + 1))
done < <(find "$RUN_COMMAND_RESULTS_DIRECTORY" -maxdepth 1 -type f -name '*.json' -print0 | sort -z)

if (( result_count == 0 )); then
  printf 'No Run Command results were produced.\n'
fi
