#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<EOF
Usage: $(basename "$0") -o <organization> -n <pool-name> [-p <project>] [-m <managed-identity>] [-a]

Create an Azure DevOps agent pool.

Options:
  -o  Azure DevOps organization URL (e.g. https://dev.azure.com/myorg)
  -n  Agent pool name
  -p  Project name to share the pool with (optional)
  -m  Managed identity display name to add as Administrator (optional)
  -a  Auto-provision pool for all projects (flag, default: false)
  -h  Show this help message
EOF
}

ORGANIZATION=""
POOL_NAME=""
PROJECT=""
MANAGED_IDENTITY=""
AUTO_PROVISION="false"

while getopts ":o:n:p:m:ah" opt; do
  case $opt in
    o) ORGANIZATION="$OPTARG" ;;
    n) POOL_NAME="$OPTARG" ;;
    p) PROJECT="$OPTARG" ;;
    m) MANAGED_IDENTITY="$OPTARG" ;;
    a) AUTO_PROVISION="true" ;;
    h) usage; exit 0 ;;
    :) echo "Error: option -$OPTARG requires an argument." >&2; usage; exit 1 ;;
    \?) echo "Error: unknown option -$OPTARG." >&2; usage; exit 1 ;;
  esac
done

if [[ -z "$ORGANIZATION" || -z "$POOL_NAME" ]]; then
  echo "Error: -o and -n are required." >&2
  usage
  exit 1
fi

if ! az extension show --name azure-devops &>/dev/null; then
  echo "Installing azure-devops CLI extension..."
  az extension add --name azure-devops
fi

az devops configure --defaults organization="$ORGANIZATION"

echo "Creating agent pool '$POOL_NAME'..."
POOL_JSON=$(az devops invoke \
  --area distributedtask \
  --resource pools \
  --route-parameters organizationId="$ORGANIZATION" \
  --http-method POST \
  --api-version "7.1" \
  --in-file /dev/stdin <<EOF
{
  "name": "$POOL_NAME",
  "poolType": "automation",
  "autoProvision": $AUTO_PROVISION
}
EOF
)

POOL_ID=$(echo "$POOL_JSON" | jq '.id')
echo "Created agent pool '$POOL_NAME' with ID: $POOL_ID"

if [[ -n "$PROJECT" ]]; then
  echo "Sharing pool with project '$PROJECT'..."
  az devops invoke \
    --area distributedtask \
    --resource queues \
    --route-parameters project="$PROJECT" \
    --http-method POST \
    --api-version "7.1" \
    --in-file /dev/stdin <<EOF
{
  "name": "$POOL_NAME",
  "pool": { "id": $POOL_ID }
}
EOF
  echo "Pool shared with project '$PROJECT'."
fi

if [[ -n "$MANAGED_IDENTITY" ]]; then
  echo "Looking up managed identity '$MANAGED_IDENTITY' in Azure DevOps..."
  IDENTITY_JSON=$(az devops invoke \
    --area IMS \
    --resource identities \
    --http-method GET \
    --api-version "7.1" \
    --query-parameters "searchFilter=General" "filterValue=$MANAGED_IDENTITY")

  USER_ID=$(echo "$IDENTITY_JSON" | jq -r '.value[0].id')
  if [[ -z "$USER_ID" || "$USER_ID" == "null" ]]; then
    echo "Error: managed identity '$MANAGED_IDENTITY' not found in Azure DevOps." >&2
    exit 1
  fi
  echo "Found managed identity with ID: $USER_ID"

  echo "Assigning Administrator role on pool..."
  ACCESS_TOKEN=$(az account get-access-token \
    --resource "499b84ac-1321-427f-aa17-267ca6975798" \
    --query accessToken -o tsv)

  curl -s -X PUT \
    "https://dev.azure.com/${ORGANIZATION#https://dev.azure.com/}/_apis/securityroles/scopes/distributedtask.agentpoolrole/roleassignments/resources/${POOL_ID}?api-version=7.1-preview.1" \
    -H "Authorization: Bearer $ACCESS_TOKEN" \
    -H "Content-Type: application/json" \
    -d "[{\"userId\":\"$USER_ID\",\"roleName\":\"Administrator\"}]"

  echo "Assigned Administrator role to '$MANAGED_IDENTITY'."
fi

echo "Done."
