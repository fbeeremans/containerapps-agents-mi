#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<EOF
Usage: $(basename "$0") -o <organization> -s <app-id-or-name>

Add an Azure AD service principal to an Azure DevOps organization with Basic license.

Options:
  -o  Azure DevOps organization URL (e.g. https://dev.azure.com/myorg)
  -s  Service principal app ID or display name
  -h  Show this help message
EOF
}

ORGANIZATION=""
SP_ID=""

while getopts ":o:s:h" opt; do
  case $opt in
    o) ORGANIZATION="$OPTARG" ;;
    s) SP_ID="$OPTARG" ;;
    h) usage; exit 0 ;;
    :) echo "Error: option -$OPTARG requires an argument." >&2; usage; exit 1 ;;
    \?) echo "Error: unknown option -$OPTARG." >&2; usage; exit 1 ;;
  esac
done

if [[ -z "$ORGANIZATION" || -z "$SP_ID" ]]; then
  echo "Error: -o and -s are required." >&2
  usage
  exit 1
fi

echo "Looking up service principal '$SP_ID'..."
SP_JSON=$(az ad sp list --display-name "$SP_ID" --query "[0].{id:id,displayName:displayName}" -o json 2>/dev/null)
if [[ -z "$SP_JSON" || "$SP_JSON" == "null" ]]; then
  SP_JSON=$(az ad sp show --id "$SP_ID" --query "{id:id,displayName:displayName}" -o json 2>/dev/null)
fi
OBJECT_ID=$(echo "$SP_JSON" | jq -r '.id')
DISPLAY_NAME=$(echo "$SP_JSON" | jq -r '.displayName')
if [[ -z "$OBJECT_ID" || "$OBJECT_ID" == "null" ]]; then
  echo "Error: service principal '$SP_ID' not found." >&2
  exit 1
fi
echo "Found: $DISPLAY_NAME ($OBJECT_ID)"

if ! az extension show --name azure-devops &>/dev/null; then
  echo "Installing azure-devops CLI extension..."
  az extension add --name azure-devops
fi

az devops configure --defaults organization="$ORGANIZATION"

echo "Adding service principal to Azure DevOps organization..."
az devops invoke \
  --area MemberEntitlementManagement \
  --resource serviceprincipalentitlements \
  --http-method PATCH \
  --api-version "7.1-preview" \
  --media-type "application/json-patch+json" \
  --in-file /dev/stdin <<EOF
[{"from":"","op":0,"path":"","value":{"accessLevel":{"licensingSource":1,"accountLicenseType":2,"msdnLicenseType":0,"gitHubLicenseType":0,"licenseDisplayName":"Basic","status":0,"statusMessage":"","assignmentSource":1},"servicePrincipal":{"displayName":"$DISPLAY_NAME","origin":"aad","originId":"$OBJECT_ID","subjectKind":"servicePrincipal"}}}]
EOF

echo "Done."
