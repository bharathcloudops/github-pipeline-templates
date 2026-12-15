#!/usr/bin/env bash

#==============================================================================
# K3S AND DATABASE OPERATION PREPARATION
#==============================================================================

set -euo pipefail

: "${GITHUB_OUTPUT:?GITHUB_OUTPUT is required}"
: "${OPS_KIND:?OPS_KIND is required}"
: "${OPS_ACTION:?OPS_ACTION is required}"
: "${OPS_AUTOMATION_REPOSITORY:?OPS_AUTOMATION_REPOSITORY is required}"
: "${OPS_AUTOMATION_REF:?OPS_AUTOMATION_REF is required}"
: "${OPS_MAX_PAGES:?OPS_MAX_PAGES is required}"
: "${OPS_TARGET_NAME:?OPS_TARGET_NAME is required}"
: "${OPS_TARGET_INSTANCE_ID:?OPS_TARGET_INSTANCE_ID is required}"

namespace="${OPS_NAMESPACE:-}"
name="${OPS_NAME:-}"
extra="${OPS_EXTRA:-}"
confirm="${OPS_CONFIRM:-}"
engine="${OPS_ENGINE:-}"
database="${OPS_DATABASE:-}"
release="${OPS_RELEASE:-}"
database_host="${OPS_DATABASE_HOST:-}"

fail() {
  printf '%s\n' "$1" >&2
  exit 1
}

#==============================================================================
# INPUT VALIDATION
#==============================================================================

[[ "$OPS_KIND" =~ ^(k3s|database)$ ]] || fail "OPS_KIND must be k3s or database."
[[ "$OPS_AUTOMATION_REPOSITORY" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || fail "Automation repository is invalid."
[[ "$OPS_AUTOMATION_REF" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Automation ref must be an immutable release tag."
[[ "$OPS_ACTION" =~ ^[a-z][a-z-]{1,30}$ ]] || fail "Action is invalid."
[[ "$OPS_MAX_PAGES" =~ ^[1-9]$ ]] || fail "max_pages must be 1 to 9."
[[ "$OPS_TARGET_NAME" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]{0,63}$ ]] || fail "Target name is invalid."
[[ "$OPS_TARGET_INSTANCE_ID" =~ ^ocid1\.instance\.oc1\.[a-z0-9.-]+$ ]] || fail "Target instance OCID is invalid."

for value in "$namespace" "$name" "$extra" "$confirm" "$engine" "$database" "$release" "$database_host"; do
  (( ${#value} <= 255 )) || fail "Inputs are limited to 255 characters."
  [[ "$value" =~ ^[A-Za-z0-9._:/@-]*$ ]] || fail "Inputs may only contain letters, digits and . _ : / @ -"
done

#==============================================================================
# CHANGE CLASSIFICATION AND CONFIRMATION
#==============================================================================

is_change=false
expected_confirmation=""
confirmation_scope=""
if [[ "$OPS_KIND" == "k3s" ]]; then
  [[ "$OPS_ACTION" =~ ^(overview|nodes|namespaces|capacity|top|pods|deployments|services|ingress|events|pvc|secret-names|describe|logs|helm-list|helm-status|restart|scale|rollback|delete-pod|decommission)$ ]] || fail "Unsupported K3s action."
  if [[ "$OPS_ACTION" =~ ^(restart|scale|rollback|delete-pod|decommission)$ ]]; then
    is_change=true
    expected_confirmation="$OPS_ACTION:$namespace/$name"
  fi
else
  [[ "$engine" =~ ^(mariadb|postgres|oci-mysql)$ ]] || fail "Unsupported database engine."
  [[ "$OPS_ACTION" =~ ^(status|health|connectivity|list-databases|list-users|sizes|connections|table-sizes|create-database|backup-now)$ ]] || fail "Unsupported database action."
  if [[ "$OPS_ACTION" == "create-database" ]]; then
    is_change=true
    confirmation_scope="$namespace"
    [[ "$engine" != "oci-mysql" ]] || confirmation_scope="oci-mysql"
    expected_confirmation="$OPS_ACTION:$confirmation_scope/$database"
  elif [[ "$OPS_ACTION" == "backup-now" ]]; then
    is_change=true
    expected_confirmation="$OPS_ACTION:$namespace"
  fi
fi

if [[ "$is_change" == "true" && "$confirm" != "$expected_confirmation" ]]; then
  fail "This action changes the platform. Set confirm to exactly: $expected_confirmation"
fi

#==============================================================================
# PAGE MATRIX
#==============================================================================

pages="$OPS_MAX_PAGES"
[[ "$is_change" == "false" ]] || pages=1

skip_host=false
if [[ "$OPS_KIND" == "database" && "$engine" == "oci-mysql" && "$OPS_ACTION" == "status" ]]; then
  skip_host=true
fi

matrix=$(jq -cn \
  --argjson pages "$pages" \
  --arg kind "$OPS_KIND" \
  --arg repository "$OPS_AUTOMATION_REPOSITORY" \
  --arg ref "$OPS_AUTOMATION_REF" \
  --arg action "$OPS_ACTION" \
  --arg namespace "$namespace" \
  --arg name "$name" \
  --arg extra "$extra" \
  --arg confirm "$confirm" \
  --arg engine "$engine" \
  --arg database "$database" \
  --arg release "$release" \
  --arg host "$database_host" \
  --arg target_name "$OPS_TARGET_NAME" \
  --arg instance_id "$OPS_TARGET_INSTANCE_ID" '
  def target($arguments): [{name: $target_name, instance_id: $instance_id, arguments: $arguments}] | tojson;
  {include: [range(1; $pages + 1) as $page |
    {page: $page,
     targets_json: (if $kind == "k3s"
       then target([$repository, $ref, $action, $namespace, $name, $extra, ($page | tostring), $confirm])
       else target([$repository, $ref, $engine, $action, (if $engine == "oci-mysql" then $host else $namespace end), $database, $release, ($page | tostring), $confirm]) end)}]}')

{
  printf 'is_change=%s\n' "$is_change"
  printf 'skip_host=%s\n' "$skip_host"
  printf 'matrix=%s\n' "$matrix"
} >> "$GITHUB_OUTPUT"
printf 'Prepared %s operation %s with %s page(s).\n' "$OPS_KIND" "$OPS_ACTION" "$pages"
