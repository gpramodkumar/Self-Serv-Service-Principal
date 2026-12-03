#!/usr/bin/env bash
# generate-output-json.sh
# Generates a JSON file containing all service principals managed by Terraform,
# grouped by business unit. Parses Terraform state only.
#
# Usage: ./scripts/generate-output-json.sh [output_file]
#
# Arguments:
#   output_file: Path to write the generated JSON file.
#                Defaults to 'service_principals.json'
#
# Prerequisites:
#   - Terraform must have been successfully applied
#   - State must be accessible (terraform show -json must work)
#   - jq must be installed for JSON parsing and generation
#
# Output: Creates a JSON file with service principal details grouped by business unit

set -euo pipefail

# Color output for better visibility
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Error trap for debugging
trap 'echo -e "${RED}❌ Error on line $LINENO${NC}" >&2' ERR

# Determine repo root and output file path
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT_FILE="${1:-service_principals.json}"

# Make output file path absolute if relative
if [[ "$OUTPUT_FILE" != /* ]]; then
  OUTPUT_FILE="${REPO_ROOT}/${OUTPUT_FILE}"
fi

# Check if required tools are installed
for tool in terraform jq; do
  if ! command -v "$tool" &> /dev/null; then
    echo -e "${RED}Error: $tool is required but not installed${NC}" >&2
    exit 1
  fi
done

echo -e "${GREEN}📊 Fetching Terraform state...${NC}"

# Get Terraform state as JSON
if ! TERRAFORM_STATE=$(terraform show -json 2>&1); then
  echo -e "${RED}❌ Failed to fetch Terraform state${NC}" >&2
  echo -e "${YELLOW}Error output:${NC}" >&2
  echo "$TERRAFORM_STATE" >&2
  exit 1
fi

echo -e "${GREEN}✓ Terraform state fetched successfully${NC}"

echo -e "${GREEN}🔍 Parsing service principals from state and building JSON...${NC}"

# Build final JSON by processing Terraform state only.
# Owners are mapped from data.azuread_users.owners object IDs to UPNs within each module.
# If a UPN is in guest format, convert it back to standard format.

final_json=$(echo "$TERRAFORM_STATE" | jq \
  '
  def to_standard_upn:
    if (type != "string") then
      empty
    elif test("#EXT#@") then
      (split("#EXT#@")[0]) as $left |
      ($left | sub("_(?<domain>b2b|corp)\\.example\\.com$"; "@\(.domain).example.com"))
    else
      .
    end;

  reduce ((.values.root_module.child_modules // [])[] |
    select(.address | contains("app_registrations_"))) as $module (
    {};

    # Extract business unit from module address
    ($module.address | match("app_registrations_([^[]+)") | .captures[0].string) as $bu |

    # Build owner lookup map for this module from data source values
    # data.azuread_users.owners exposes object_ids and user_principal_names arrays.
    (reduce ($module.resources[]
      | select(.mode == "data" and .type == "azuread_users" and .name == "owners")) as $d (
      {};
      ($d.values.object_ids // []) as $oids |
      ($d.values.user_principal_names // []) as $upns |
      reduce range(0; [($oids|length), ($upns|length)] | min) as $i (
        .;
        .[$oids[$i]] = ($upns[$i] | to_standard_upn)
      )
    )) as $owner_lookup |

    # Get the application and service principal resources (one of each per module instance).
    # The application object ID is used as the key; the SP object ID is stored as sp_oid.
    (first($module.resources[] | select(.type == "azuread_application" and .name == "main"))) as $app |
    (first($module.resources[] | select(.type == "azuread_service_principal" and .name == "main"))) as $sp |

    ($app.values.object_id // "") as $app_oid |
    ($sp.values.object_id // "") as $sp_oid |
    ($sp.values.display_name // "") as $display_name |
    ($sp.values.client_id // "") as $client_id |

    # Resolve owner object IDs to UPNs when possible.
    # Some non-user owners (e.g., service principals) may not map to UPNs.
    ([($sp.values.owners // [])[]? | $owner_lookup[.]?] | map(select(. != null and . != "")) | unique | sort) as $owners |

    # Only add if required fields exist
    if ($app_oid != "" and $display_name != "" and $client_id != "") then
      .[$bu] //= {} |
      .[$bu][$app_oid] = {
        display_name: $display_name,
        client_id: $client_id,
        sp_oid: $sp_oid,
        owners: $owners
      }
    else
      .
    end
  )
  '
)

# Create output directory if needed
mkdir -p "$(dirname "$OUTPUT_FILE")"

# Write JSON file
echo -e "${GREEN}💾 Writing service principals to $OUTPUT_FILE...${NC}"
echo "$final_json" | jq '.' > "$OUTPUT_FILE"

# Print summary
total_sps=$(echo "$final_json" | jq '[.[] | length] | add // 0')
total_bus=$(echo "$final_json" | jq 'length')

echo -e "${GREEN}✅ Generated JSON with $total_sps service principals across $total_bus business unit(s)${NC}"
if [ "$total_bus" -gt 0 ]; then
  echo "$final_json" | jq -r 'to_entries[] | "   \(.key): \(.value | length)"'
fi

exit 0
