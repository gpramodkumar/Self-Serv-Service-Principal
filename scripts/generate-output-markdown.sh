#!/usr/bin/env bash
# generate-output-markdown.sh
# Reads the JSON manifest and generates markdown output files for each app registration.
# Queries Terraform state to extract app details and writes them to output/<bu>/<filename>.md
#
# Usage: ./scripts/generate-output-markdown.sh <manifest-path>
#
# Arguments:
#   manifest-path: Path to JSON manifest from detect-changed-apps.sh
#
# Prerequisites:
#   - Terraform must have been successfully applied
#   - State must be accessible (terraform show -json must work)
#   - jq must be installed for JSON parsing
#
# Output: Creates/updates markdown files in output/<business_unit>/<yaml_file>.md

set -euo pipefail

# Color output for better visibility
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Error trap for debugging
trap 'echo -e "${RED}❌ Error on line $LINENO${NC}" >&2' ERR

# Validate arguments
if [ $# -ne 1 ]; then
  echo -e "${RED}Error: Invalid arguments${NC}" >&2
  echo "Usage: $0 <manifest-path>" >&2
  echo "Example: $0 \$RUNNER_TEMP/new-apps-manifest.json" >&2
  exit 1
fi

MANIFEST_PATH="$1"

if [ ! -f "$MANIFEST_PATH" ]; then
  echo -e "${RED}Error: Manifest file not found: $MANIFEST_PATH${NC}" >&2
  exit 1
fi

# Check if jq is installed
if ! command -v jq &> /dev/null; then
  echo -e "${RED}Error: jq is required but not installed${NC}" >&2
  echo -e "${YELLOW}Install jq: https://jqlang.github.io/jq/download/${NC}" >&2
  exit 1
fi

echo -e "${GREEN}📄 Reading manifest from: $MANIFEST_PATH${NC}"

# Read and parse JSON manifest using jq
MANIFEST_CONTENT=$(cat "$MANIFEST_PATH")

echo -e "${BLUE}Manifest content:${NC}"
echo "$MANIFEST_CONTENT" | jq '.'
echo ""

# Count items in manifest using jq
ITEM_COUNT=$(echo "$MANIFEST_CONTENT" | jq 'length')

if [ "$ITEM_COUNT" -eq 0 ]; then
  echo -e "${YELLOW}ℹ️  No apps to process (empty manifest)${NC}"
  exit 0
fi

echo -e "${BLUE}Processing $ITEM_COUNT app registration(s)...${NC}"

# Track failures - use a temp file since the while loop runs in a subshell
FAILURE_FILE=$(mktemp)
echo "0" > "$FAILURE_FILE"

# Get full Terraform state as JSON once (more efficient than querying per module)
echo -e "${YELLOW}🔍 Fetching Terraform state...${NC}"
set +e
TERRAFORM_STATE=$(terraform show -json 2>&1)
TF_SHOW_EXIT=$?
set -e

if [ $TF_SHOW_EXIT -ne 0 ]; then
  echo -e "${RED}❌ Failed to fetch Terraform state${NC}" >&2
  echo -e "${YELLOW}Error output:${NC}" >&2
  echo "$TERRAFORM_STATE" >&2
  rm -f "$FAILURE_FILE"
  exit 1
fi

echo -e "${GREEN}✓ Terraform state fetched successfully${NC}"

# Process each item in the JSON array
# Parse manifest with grep/sed/awk to extract business_unit, yaml_file, and action
echo -e "${BLUE}Starting manifest processing...${NC}"

# Use jq to parse the manifest properly
if ! command -v jq &> /dev/null; then
  echo -e "${RED}Error: jq is required but not installed${NC}" >&2
  exit 1
fi

# Process each item in the manifest using jq
echo "$MANIFEST_CONTENT" | jq -c '.[]' | while IFS= read -r item; do
  BUSINESS_UNIT=$(echo "$item" | jq -r '.business_unit')
  YAML_FILE=$(echo "$item" | jq -r '.yaml_file')
  MODULE_ADDRESS=$(echo "$item" | jq -r '.module_address')
  ACTION=$(echo "$item" | jq -r '.action')

  # Extract owners and format for markdown, noting the primary owner
  PRIMARY_OWNER=$(echo "$item" | jq -r '.primary_owner // ""')
  ADDITIONAL_OWNERS=$(echo "$item" | jq -r '.additional_owners[]?' 2>/dev/null || echo "")

  if [ -z "$PRIMARY_OWNER" ] || [ "$PRIMARY_OWNER" = "null" ]; then
    OWNERS="  - (no owners specified)"
  else
    OWNERS="  - ${PRIMARY_OWNER} (primary)"
    if [ -n "$ADDITIONAL_OWNERS" ]; then
      OWNERS="${OWNERS}
$(echo "$ADDITIONAL_OWNERS" | sed 's/^/  - /')"
    fi
  fi

  echo ""
  echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  echo -e "${BLUE}Processing: ${BUSINESS_UNIT}/${YAML_FILE} [${ACTION}]${NC}"
  echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"

  # Handle deletion case
  if [ "$ACTION" = "delete" ]; then
    OUTPUT_FILE="output/${BUSINESS_UNIT}/${YAML_FILE}.md"
    if [ -f "$OUTPUT_FILE" ]; then
      rm -f "$OUTPUT_FILE"
      echo -e "${GREEN}✅ Deleted output file: ${OUTPUT_FILE}${NC}"
    else
      echo -e "${YELLOW}ℹ️  Output file does not exist: ${OUTPUT_FILE}${NC}"
    fi
    continue
  fi

  # Construct module and resource addresses for jq queries
  MODULE_ADDR="module.app_registrations_${BUSINESS_UNIT}[\"${YAML_FILE}\"]"
  APP_RESOURCE_ADDR="${MODULE_ADDR}.azuread_application.main"
  SP_RESOURCE_ADDR="${MODULE_ADDR}.azuread_service_principal.main"

  echo -e "${YELLOW}📊 Extracting app registration details from state...${NC}"

  # Extract app registration details using jq
  # Navigate: root_module.child_modules -> find module by address -> resources -> find resource by address -> values
  DISPLAY_NAME=$(echo "$TERRAFORM_STATE" | jq -r --arg mod "$MODULE_ADDR" --arg res "$APP_RESOURCE_ADDR" \
    '.values.root_module.child_modules[]? | select(.address == $mod) | .resources[]? | select(.address == $res) | .values.display_name' 2>/dev/null || echo "")
  CLIENT_ID=$(echo "$TERRAFORM_STATE" | jq -r --arg mod "$MODULE_ADDR" --arg res "$APP_RESOURCE_ADDR" \
    '.values.root_module.child_modules[]? | select(.address == $mod) | .resources[]? | select(.address == $res) | .values.client_id' 2>/dev/null || echo "")
  APP_OBJECT_ID=$(echo "$TERRAFORM_STATE" | jq -r --arg mod "$MODULE_ADDR" --arg res "$APP_RESOURCE_ADDR" \
    '.values.root_module.child_modules[]? | select(.address == $mod) | .resources[]? | select(.address == $res) | .values.object_id' 2>/dev/null || echo "")

  echo -e "${YELLOW}📊 Extracting service principal details from state...${NC}"

  # Extract service principal object ID using jq
  SP_OBJECT_ID=$(echo "$TERRAFORM_STATE" | jq -r --arg mod "$MODULE_ADDR" --arg res "$SP_RESOURCE_ADDR" \
    '.values.root_module.child_modules[]? | select(.address == $mod) | .resources[]? | select(.address == $res) | .values.object_id' 2>/dev/null || echo "")

  # Hardcoded tenant domain - could also be extracted from state if needed
  TENANT_ID="yourtenant.onmicrosoft.com"

  # Validate that we got the required fields
  # Also check for jq's "null" string output
  if [ -z "$DISPLAY_NAME" ] || [ "$DISPLAY_NAME" = "null" ] || \
     [ -z "$CLIENT_ID" ] || [ "$CLIENT_ID" = "null" ] || \
     [ -z "$APP_OBJECT_ID" ] || [ "$APP_OBJECT_ID" = "null" ] || \
     [ -z "$SP_OBJECT_ID" ] || [ "$SP_OBJECT_ID" = "null" ]; then
    echo -e "${RED}❌ Failed to extract required fields from Terraform state${NC}" >&2
    echo -e "${YELLOW}   Display Name: ${DISPLAY_NAME:-MISSING}${NC}" >&2
    echo -e "${YELLOW}   Client ID: ${CLIENT_ID:-MISSING}${NC}" >&2
    echo -e "${YELLOW}   App Object ID: ${APP_OBJECT_ID:-MISSING}${NC}" >&2
    echo -e "${YELLOW}   SP Object ID: ${SP_OBJECT_ID:-MISSING}${NC}" >&2
    echo -e "${YELLOW}Module address: module.app_registrations_${BUSINESS_UNIT}[\"${YAML_FILE}\"]${NC}" >&2
    echo -e "${YELLOW}This module or its resources may not exist in the state.${NC}" >&2
    echo "1" > "$FAILURE_FILE"
    continue
  fi

  echo -e "${GREEN}✓${NC} Display Name: $DISPLAY_NAME"
  echo -e "${GREEN}✓${NC} Client ID: $CLIENT_ID"
  echo -e "${GREEN}✓${NC} App Object ID: $APP_OBJECT_ID"
  echo -e "${GREEN}✓${NC} SP Object ID: $SP_OBJECT_ID"

  # Create output directory if it doesn't exist
  OUTPUT_DIR="output/${BUSINESS_UNIT}"
  mkdir -p "$OUTPUT_DIR"

  OUTPUT_FILE="${OUTPUT_DIR}/${YAML_FILE}.md"

  # Get current timestamp
  TIMESTAMP=$(date -u +"%Y-%m-%d %H:%M:%S UTC")

  # Generate markdown file
  cat > "$OUTPUT_FILE" <<EOF
# Application Registration: ${DISPLAY_NAME}

- **Generated:** ${TIMESTAMP}
- **Business Unit:** ${BUSINESS_UNIT}
- **Source YAML:** [${BUSINESS_UNIT}/${YAML_FILE}.yaml](https://github.com/your-org/sp-automation/blob/main/${BUSINESS_UNIT}/${YAML_FILE}.yaml)

---

## Application Identifiers

| Property | Value |
|----------|-------|
| **Display Name** | \`${DISPLAY_NAME}\` |
| **Client ID** (Application ID) | \`${CLIENT_ID}\` |
| **Application Object ID** | \`${APP_OBJECT_ID}\` |
| **Service Principal Object ID** | \`${SP_OBJECT_ID}\` |
| **Tenant** | \`${TENANT_ID}\` |

---

## Owners

${OWNERS}

---

## Usage

### Azure CLI

\`\`\`bash
# Show application details
az ad app show --id ${CLIENT_ID}

# Show service principal details
az ad sp show --id ${CLIENT_ID}

# Show service principal by object ID
az ad sp show --id ${SP_OBJECT_ID}
\`\`\`

### PowerShell

\`\`\`powershell
# Show application details
Get-AzADApplication -ApplicationId ${CLIENT_ID}

# Show service principal details
Get-AzADServicePrincipal -ApplicationId ${CLIENT_ID}

# Show service principal by object ID
Get-AzADServicePrincipal -ObjectId ${SP_OBJECT_ID}
\`\`\`

---

## Notes

- This file is automatically generated when the corresponding YAML file is created or updated.
- **Do not edit this file manually** - changes will be overwritten.
- To modify the application registration, edit the source YAML file in the main branch and submit a pull request.
- **Client secrets and certificates** are not stored in this file. Retrieve them separately through secure channels.

---

**Last Updated:** ${TIMESTAMP}
EOF

  echo -e "${GREEN}✅ Output written to: ${OUTPUT_FILE}${NC}"
done

WHILE_EXIT=$?
echo -e "${BLUE}While loop completed with exit code: $WHILE_EXIT${NC}"
if [ $WHILE_EXIT -ne 0 ]; then
  echo -e "${RED}❌ Processing loop failed with exit code $WHILE_EXIT${NC}" >&2
  rm -f "$FAILURE_FILE"
  exit $WHILE_EXIT
fi

echo ""
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"

# Check if any failures occurred
echo -e "${BLUE}Checking for failures...${NC}"
if [ ! -f "$FAILURE_FILE" ]; then
  echo -e "${RED}❌ Failure tracking file disappeared: $FAILURE_FILE${NC}" >&2
  exit 1
fi
HAD_FAILURES=$(cat "$FAILURE_FILE")
echo -e "${BLUE}Failure file content: $HAD_FAILURES${NC}"
rm -f "$FAILURE_FILE"

if [ "$HAD_FAILURES" = "1" ]; then
  echo -e "${RED}❌ One or more app registrations failed to process${NC}" >&2
  exit 1
else
  echo -e "${GREEN}✅ All app registrations processed successfully${NC}"
fi

echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
