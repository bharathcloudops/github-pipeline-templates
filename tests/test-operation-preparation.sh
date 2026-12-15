#!/usr/bin/env bash

#==============================================================================
# K3S AND DATABASE OPERATION PREPARATION TEST
#==============================================================================

set -euo pipefail

repository_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
script="$repository_root/scripts/ops/prepare-operation.sh"
temporary_root=$(mktemp -d)
trap 'rm -rf "$temporary_root"' EXIT

base_environment=(
  OPS_AUTOMATION_REPOSITORY=bharathcloudops/shared-host-automation
  OPS_AUTOMATION_REF=v0.3.22
  OPS_MAX_PAGES=3
  OPS_TARGET_NAME=k3s
  OPS_TARGET_INSTANCE_ID=ocid1.instance.oc1.ap-hyderabad-1.example
)

prepare() {
  : > "$temporary_root/output"
  env "${base_environment[@]}" GITHUB_OUTPUT="$temporary_root/output" "$@" bash "$script" >/dev/null
}

#==============================================================================
# READ ACTIONS
#==============================================================================

prepare OPS_KIND=k3s OPS_ACTION=pods OPS_NAMESPACE=all
grep -q '^is_change=false$' "$temporary_root/output"
[[ $(grep '^matrix=' "$temporary_root/output" | sed 's/^matrix=//' | jq '.include | length') == 3 ]]
grep '^matrix=' "$temporary_root/output" | sed 's/^matrix=//' \
  | jq -e '.include[2].targets_json | fromjson | .[0].arguments | .[2] == "pods" and .[6] == "3"' >/dev/null

#==============================================================================
# CHANGE CONFIRMATION
#==============================================================================

if prepare OPS_KIND=k3s OPS_ACTION=restart OPS_NAMESPACE=vrelton OPS_NAME=vrelton 2>/dev/null; then
  printf 'A K3s change without confirmation must fail.\n' >&2
  exit 1
fi
prepare OPS_KIND=k3s OPS_ACTION=restart OPS_NAMESPACE=vrelton OPS_NAME=vrelton OPS_CONFIRM=restart:vrelton/vrelton
grep -q '^is_change=true$' "$temporary_root/output"
[[ $(grep '^matrix=' "$temporary_root/output" | sed 's/^matrix=//' | jq '.include | length') == 1 ]]

if prepare OPS_KIND=k3s OPS_ACTION=decommission OPS_NAMESPACE=ignitox OPS_NAME=ignitox 2>/dev/null; then
  printf 'A decommission without confirmation must fail.\n' >&2
  exit 1
fi
prepare OPS_KIND=k3s OPS_ACTION=decommission OPS_NAMESPACE=ignitox OPS_NAME=ignitox OPS_CONFIRM=decommission:ignitox/ignitox
grep -q '^is_change=true$' "$temporary_root/output"

#==============================================================================
# DATABASE OPERATIONS
#==============================================================================

prepare OPS_KIND=database OPS_ENGINE=oci-mysql OPS_ACTION=status
grep -q '^skip_host=true$' "$temporary_root/output"
prepare OPS_KIND=database OPS_ENGINE=oci-mysql OPS_ACTION=sizes OPS_DATABASE_HOST=10.10.20.5
grep '^matrix=' "$temporary_root/output" | sed 's/^matrix=//' \
  | jq -e '.include[0].targets_json | fromjson | .[0].arguments | .[2] == "oci-mysql" and .[4] == "10.10.20.5"' >/dev/null
prepare OPS_KIND=database OPS_ENGINE=oci-mysql OPS_ACTION=create-database OPS_DATABASE=shop OPS_CONFIRM=create-database:oci-mysql/shop OPS_DATABASE_HOST=10.10.20.5
if prepare OPS_KIND=database OPS_ENGINE=mariadb OPS_ACTION=create-database OPS_NAMESPACE=ignitox OPS_DATABASE=shop OPS_CONFIRM=nope 2>/dev/null; then
  printf 'A database change without confirmation must fail.\n' >&2
  exit 1
fi

#==============================================================================
# UNSAFE INPUT REJECTION
#==============================================================================

if prepare OPS_KIND=k3s OPS_ACTION=pods 'OPS_NAMESPACE=x; rm -rf /' 2>/dev/null; then
  printf 'Unsafe characters must be rejected.\n' >&2
  exit 1
fi
if prepare OPS_KIND=k3s OPS_ACTION=exec-shell 2>/dev/null; then
  printf 'Unsupported actions must be rejected.\n' >&2
  exit 1
fi

printf 'Operation preparation test passed.\n'
