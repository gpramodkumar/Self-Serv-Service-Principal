#!/usr/bin/env bash
# detect-changed-apps.sh
# Detects YAML files changed across a git range and generates a JSON
# manifest for downstream processing.
#
# Usage:
#   ./scripts/detect-changed-apps.sh <manifest-output-path>
#   ./scripts/detect-changed-apps.sh <base-ref> <manifest-output-path>
#
# Arguments:
#   manifest-output-path: Path where JSON manifest will be written
#   base-ref: Optional git reference to compare against (e.g., HEAD^, origin/main)
#
# Behavior:
#   - If base-ref is provided, compare <base-ref>..HEAD
#   - If running in a pull_request workflow and no base-ref is provided,
#     compare merge-base(HEAD, origin/$GITHUB_BASE_REF)..HEAD
#   - Otherwise, default to HEAD^..HEAD
#
# Output: JSON array written to manifest-output-path with structure:
# [
#   {
#     "business_unit": "engineering",
#     "yaml_file": "sp_test2",
#     "module_address": "module.app_registrations_engineering[\"sp_test2\"]",
#     "action": "create_or_update",  // or "delete"
#     "primary_owner": "user1@b2b.example.com",
#     "additional_owners": ["user2@corp.example.com", "user3@corp.example.com"]
#   }
# ]

set -euo pipefail

# Color output for better visibility
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Check if required tools are installed
if ! command -v yq &> /dev/null; then
  echo -e "${RED}Error: yq is required but not installed${NC}" >&2
  echo -e "${YELLOW}Install yq: https://github.com/mikefarah/yq${NC}" >&2
  exit 1
fi

if ! command -v jq &> /dev/null; then
  echo -e "${RED}Error: jq is required but not installed${NC}" >&2
  echo -e "${YELLOW}Install jq: https://jqlang.github.io/jq/download/${NC}" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
BU_CONFIG_FILE="${REPO_ROOT}/business_units.yaml"

if [ ! -f "$BU_CONFIG_FILE" ]; then
  echo -e "${RED}Error: Business unit config file not found: $BU_CONFIG_FILE${NC}" >&2
  exit 1
fi

# Load valid business units from shared YAML config
VALID_BUS=()
while IFS= read -r bu; do
  [ -n "$bu" ] && VALID_BUS+=("$bu")
done < <(yq eval '.business_units[]' "$BU_CONFIG_FILE" 2>/dev/null)

if [ ${#VALID_BUS[@]} -eq 0 ]; then
  echo -e "${RED}Error: No business units found in $BU_CONFIG_FILE${NC}" >&2
  exit 1
fi

# Business-unit directories live at the repo root (no shared wrapper
# directory), alongside infrastructure directories like modules/, scripts/,
# hack/, schemas/, output/. We can't safely scan the whole repo root for
# "stray" unlisted directories - every infrastructure directory would
# false-positive as an unlisted BU. Instead, check the thing that actually
# matters: every BU listed in business_units.yaml must have a matching
# top-level directory.
for bu in "${VALID_BUS[@]}"; do
  if [ ! -d "${REPO_ROOT}/${bu}" ]; then
    echo -e "${RED}❌ business_units.yaml lists '${bu}' but ${REPO_ROOT}/${bu}/ does not exist${NC}" >&2
    echo -e "${RED}   Create the directory or remove '${bu}' from business_units.yaml${NC}" >&2
    exit 1
  fi
done

# Validate arguments
if [ $# -lt 1 ] || [ $# -gt 2 ]; then
  echo -e "${RED}Error: Invalid arguments${NC}" >&2
  echo "Usage: $0 <manifest-output-path>" >&2
  echo "   or: $0 <base-ref> <manifest-output-path>" >&2
  echo "Examples:" >&2
  echo "  $0 \$RUNNER_TEMP/new-apps-manifest.json" >&2
  echo "  $0 origin/main \$RUNNER_TEMP/new-apps-manifest.json" >&2
  exit 1
fi

if [ $# -eq 1 ]; then
  BASE_REF=""
  MANIFEST_PATH="$1"
else
  BASE_REF="$1"
  MANIFEST_PATH="$2"
fi

if [ -z "$BASE_REF" ]; then
  if [ -n "${GITHUB_BASE_REF:-}" ]; then
    BASE_BRANCH_REF="origin/${GITHUB_BASE_REF}"

    # Ensure base branch exists locally so merge-base is reliable in CI checkouts.
    git fetch --no-tags --depth=1 origin "refs/heads/${GITHUB_BASE_REF}:refs/remotes/${BASE_BRANCH_REF}" >/dev/null 2>&1 || true

    if git rev-parse --verify "$BASE_BRANCH_REF" >/dev/null 2>&1; then
      BASE_REF=$(git merge-base HEAD "$BASE_BRANCH_REF")
      echo -e "${GREEN}PR context detected${NC}: using merge-base with ${BASE_BRANCH_REF}"
    else
      echo -e "${RED}Error: Could not resolve base branch ref ${BASE_BRANCH_REF}${NC}" >&2
      exit 1
    fi
  else
    BASE_REF="HEAD^"
  fi
fi

echo -e "${GREEN}🔍 Detecting changed YAML files...${NC}"
echo "Base ref: $BASE_REF"
echo "Manifest output: $MANIFEST_PATH"

# Get list of all changed YAML files (Added, Modified, or Deleted) in the
# top-level business-unit directories.
# Expected paths: <business_unit>/<filename>.yaml
ALL_CHANGES=$(git diff --name-status "$BASE_REF" HEAD -- '*/*.yaml' || true)

if [ -z "$ALL_CHANGES" ]; then
  echo -e "${YELLOW}ℹ️  No changed YAML files detected${NC}"
  echo "[]" > "$MANIFEST_PATH"
  exit 0
fi

echo -e "${GREEN}Found changed files:${NC}"
echo "$ALL_CHANGES"

# Initialize JSON array
JSON_ARRAY="["

FIRST=true
while IFS=$'\t' read -r status file_path; do
  # Determine action based on git status
  case "$status" in
    A|M)
      ACTION="create_or_update"
      ;;
    D)
      ACTION="delete"
      ;;
    *)
      echo -e "${YELLOW}⚠️  Skipping unknown status '$status' for: $file_path${NC}" >&2
      continue
      ;;
  esac
  # Validate path format: <bu>/<filename>.yaml
  if [[ ! "$file_path" =~ ^([a-z0-9-]+)/([a-zA-Z0-9_-]+)\.yaml$ ]]; then
    echo -e "${YELLOW}⚠️  Skipping invalid path: $file_path${NC}" >&2
    continue
  fi

  BUSINESS_UNIT="${BASH_REMATCH[1]}"
  FILENAME="${BASH_REMATCH[2]}"

  # Security check: Validate business unit against known list
  # This prevents path traversal attacks
  if [[ ! " ${VALID_BUS[*]} " =~ " ${BUSINESS_UNIT} " ]]; then
    echo -e "${RED}❌ Invalid business unit: $BUSINESS_UNIT${NC}" >&2
    echo -e "${RED}   File: $file_path${NC}" >&2
    exit 1
  fi

  # Build module address: module.app_registrations_<bu>["<filename>"]
  MODULE_ADDRESS="module.app_registrations_${BUSINESS_UNIT}[\"${FILENAME}\"]"

  # For deletions, we don't need to read the YAML (it may not exist)
  if [ "$ACTION" = "delete" ]; then
    PRIMARY_OWNER=""
    ADDITIONAL_OWNERS_JSON="[]"
  else
    # Extract owner fields from YAML file using yq
    # Use yq's alternative operator (//) to provide default if field is null or missing
    PRIMARY_OWNER=$(yq eval '.primary_owner // ""' "$file_path" 2>/dev/null)

    # Fallback to empty array if file read fails or field doesn't exist
    ADDITIONAL_OWNERS_JSON=$(yq eval '.additional_owners // [] | @json' "$file_path" 2>/dev/null || echo "[]")
  fi

  # Build JSON object using jq for proper escaping
  ITEM=$(jq -n \
    --arg bu "$BUSINESS_UNIT" \
    --arg yaml "$FILENAME" \
    --arg mod "$MODULE_ADDRESS" \
    --arg act "$ACTION" \
    --arg primary_owner "$PRIMARY_OWNER" \
    --argjson additional_owners "$ADDITIONAL_OWNERS_JSON" \
    '{
      business_unit: $bu,
      yaml_file: $yaml,
      module_address: $mod,
      action: $act,
      primary_owner: $primary_owner,
      additional_owners: $additional_owners
    }')

  # Add to array
  if [ "$FIRST" = false ]; then
    JSON_ARRAY="${JSON_ARRAY},"
  fi
  FIRST=false
  JSON_ARRAY="${JSON_ARRAY}${ITEM}"

  echo -e "${GREEN}✓${NC} Detected: ${BUSINESS_UNIT}/${FILENAME} → ${MODULE_ADDRESS} [${ACTION}]"
done <<< "$ALL_CHANGES"

# Close JSON array and format with jq
JSON_ARRAY="${JSON_ARRAY}]"
echo "$JSON_ARRAY" | jq '.' > "$MANIFEST_PATH"

echo -e "${GREEN}✅ Manifest written to: $MANIFEST_PATH${NC}"

# Show contents of JSON file for verification
cat "$MANIFEST_PATH"

# Display summary using jq
ITEM_COUNT=$(jq 'length' "$MANIFEST_PATH")
echo -e "${GREEN}📝 Total items: $ITEM_COUNT${NC}"
