#!/usr/bin/env bash

#==============================================================================
# OCI MYSQL ENDPOINT DISCOVERY
#==============================================================================

set -euo pipefail

: "${GITHUB_OUTPUT:?GITHUB_OUTPUT is required}"
: "${OCI_COMPARTMENT_OCID:?OCI_COMPARTMENT_OCID is required}"
: "${OCI_REGION:?OCI_REGION is required}"
: "${MYSQL_DISPLAY_NAME:?MYSQL_DISPLAY_NAME is required}"

[[ "$MYSQL_DISPLAY_NAME" =~ ^[A-Za-z0-9._-]{1,64}$ ]] || {
  printf 'MySQL display name is invalid.\n' >&2
  exit 1
}

listing=$(oci mysql db-system list \
  --compartment-id "$OCI_COMPARTMENT_OCID" \
  --display-name "$MYSQL_DISPLAY_NAME" \
  --region "$OCI_REGION" --all)
db_system_id=$(jq -r '[.data[] | select(."lifecycle-state" != "DELETED")][0].id // empty' <<< "$listing")
if [[ -z "$db_system_id" ]]; then
  printf 'No MySQL DB system named %s exists in the compartment.\n' "$MYSQL_DISPLAY_NAME" >&2
  exit 1
fi

details=$(oci mysql db-system get --db-system-id "$db_system_id" --region "$OCI_REGION")
host=$(jq -r '.data.endpoints[0]."ip-address" // .data."ip-address" // empty' <<< "$details")

printf 'mysql_name=%s\n' "$MYSQL_DISPLAY_NAME"
jq -r '.data | "mysql_state=\(."lifecycle-state")\nmysql_version=\(."mysql-version" // "unknown")\nmysql_storage_gb=\(."data-storage-size-in-gbs" // "unknown")\nmysql_shape=\(."shape-name" // "unknown")\nmysql_endpoint=\(.endpoints[0]."ip-address" // ."ip-address" // "unknown"):\(.endpoints[0].port // 3306)"' <<< "$details"

if [[ -n "${MYSQL_REQUIRE_HOST:-}" && -z "$host" ]]; then
  printf 'The MySQL DB system has no private endpoint address.\n' >&2
  exit 1
fi
printf 'database_host=%s\n' "$host" >> "$GITHUB_OUTPUT"
