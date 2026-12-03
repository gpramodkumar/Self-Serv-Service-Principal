# Automation Scripts

This directory contains automation scripts for the Entra ID app registration Terraform workspace. YAML schema validation itself is *not* a script in this directory — see below. To add a new business unit, see `CONTRIBUTING.md` §2 rather than this file — it's the single maintained process doc for that.

## YAML schema validation

**Purpose:** Validates every request YAML file in the top-level business-unit directories against the JSON schema (`schemas/service_principal_yaml.schema.json`).

This runs as an inline step ("Validate YAML files using JSON Schema") in `.github/workflows/apply.yaml` and `pull-request.yaml`, using the `sourcemeta/jsonschema` CLI directly — there's no separate script or Python dependency for this. The step reads `business_units.yaml` to find which top-level directories to scan, so it stays in sync automatically as business units are added or removed (see `CONTRIBUTING.md` §2). If you want to run the same check locally before opening a PR:

```bash
mapfile -t business_units < <(grep -E '^\s*-\s+' business_units.yaml | sed -E 's/^\s*-\s+//')
yaml_files=()
for bu in "${business_units[@]}"; do yaml_files+=("${bu}"/*.yaml); done
jsonschema validate schemas/service_principal_yaml.schema.json "${yaml_files[@]}"
```

(requires the `jsonschema` CLI — see [sourcemeta/jsonschema](https://github.com/sourcemeta/jsonschema))

---

### `detect-changed-apps.sh`

**Purpose:** Detects YAML files that were added, modified, or deleted across a Git diff range and generates a JSON manifest for downstream processing.

**Usage:**

```bash
./scripts/detect-changed-apps.sh <manifest-output-path>
./scripts/detect-changed-apps.sh <base-ref> <manifest-output-path>
```

**Arguments:**

- `manifest-output-path`: Path where JSON manifest will be written
- `base-ref` (optional): Git reference to compare against (e.g., `HEAD^`, `origin/main`)

**Example:**

```bash
# Auto-detect base in pull_request workflows (or default to HEAD^ locally)
./scripts/detect-changed-apps.sh /tmp/manifest.json

# Compare with main branch
./scripts/detect-changed-apps.sh origin/main /tmp/manifest.json
```

**Output Format:**

```json
[
  {
    "business_unit": "engineering",
    "yaml_file": "my_app",
    "module_address": "module.app_registrations_engineering[\"my_app\"]",
    "action": "create_or_update",
    "primary_owner": "user1@b2b.example.com",
    "additional_owners": ["user2@corp.example.com"]
  }
]
```

**Features:**

- Detects added (A), modified (M), and deleted (D) YAML files in the top-level `<business-unit>/` directories
- Supports PR-wide detection by diffing from merge-base with `origin/$GITHUB_BASE_REF` when run in pull_request workflows
- Validates business unit names against `business_units.yaml` (prevents path traversal) — does **not** validate owner email domains itself; that's the schema's job (see above)
- Generates module addresses compatible with Terraform state
- Emits `action` as `create_or_update` or `delete`
- Extracts `primary_owner` and `additional_owners` from YAML (for non-deletes)
- Outputs empty array `[]` if no changes detected
- Color-coded console output for better visibility

**Dependencies:**

- `yq` (for YAML parsing)
- `jq` (for JSON building)

---

### `generate-output-markdown.sh`

**Purpose:** Reads the JSON manifest and generates markdown output files for each app registration by querying Terraform state.

**Usage:**

```bash
./scripts/generate-output-markdown.sh <manifest-path>
```

**Arguments:**

- `manifest-path`: Path to JSON manifest from `detect-changed-apps.sh`

**Example:**

```bash
./scripts/generate-output-markdown.sh /tmp/manifest.json
```

**Prerequisites:**

- Terraform must be initialized against the state backend (see `backend-examples/`)
- Terraform apply must have completed successfully
- **jq must be installed** ([download](https://jqlang.github.io/jq/download/))

**Output:**

- Creates/updates markdown files in `output/<business_unit>/<yaml_file>.md`
- Deletes Markdown files when `action` is `delete`
- Each file contains application identifiers, owners, and usage examples

**Features:**

- Fetches full Terraform state once using `terraform show -json` for efficiency
- Parses JSON state with `jq` for precise data extraction
- Extracts client ID, object ID, and display name from app registration
- Extracts service principal object ID
- Uses manifest `primary_owner` and `additional_owners` for metadata; the primary owner is annotated with `(primary)` in the output file
- Generates formatted markdown with usage examples
- Gracefully handles missing resources (logs warning, continues)
- Creates output directories automatically

**Security:**

- Only exposes non-sensitive fields (client ID, object ID, display name)
- Never writes secrets or credentials to output files
- Uses read-only state operations

---

### `generate-output-json.sh`

**Purpose:** Generates a single JSON file (`service_principals.json` by default) listing every service principal currently managed by this workspace, grouped by business unit. Unlike `generate-output-markdown.sh`, it parses Terraform state directly rather than working off a change manifest, so it's meant to regenerate the *entire* listing rather than apply incremental updates.

**Usage:**

```bash
./scripts/generate-output-json.sh [output_file]
```

**Arguments:**

- `output_file` *(optional)*: Path to write the generated JSON file. Defaults to `service_principals.json` at the repo root.

**Prerequisites:** same as `generate-output-markdown.sh` — Terraform initialized and applied against an accessible state backend, `jq` installed.

**Called from:** `.github/workflows/generate-output-json.yaml`.

---

## Local Testing

### Testing the detection script

Works locally without any credentials:

```bash
# Test with recent commit
./scripts/detect-changed-apps.sh HEAD^ /tmp/manifest.json
cat /tmp/manifest.json

# Test auto mode (same default behavior as CI outside pull_request)
./scripts/detect-changed-apps.sh /tmp/manifest.json

# Test with specific commit range
./scripts/detect-changed-apps.sh abc123..def456 /tmp/manifest.json
```

### Testing the output-generation scripts

These need real Terraform state access, which means a working `terraform init` against whichever backend is active (see `backend-examples/`):

```bash
# With the default S3 backend example: run the VS Code task (or
# `hack/state-login.sh` / `.ps1` directly) to pick up AWS SSO credentials
# first, then:
terraform init -backend-config=backend.hcl
./scripts/generate-output-markdown.sh /tmp/manifest.json
./scripts/generate-output-json.sh
```

With the Azure Storage backend example, `az login` replaces the AWS SSO step — no other change needed.

### Debugging

Enable bash debugging for verbose output:

```bash
bash -x ./scripts/detect-changed-apps.sh /tmp/manifest.json
bash -x ./scripts/generate-output-markdown.sh /tmp/manifest.json
```

---

## Error Handling

All three scripts include comprehensive error handling:

- **Invalid arguments:** Scripts validate argument count and provide usage help
- **Invalid paths:** Detection script validates file paths and business unit names
- **Missing state:** Output scripts log warnings and continue if resources not found
- **Empty manifest:** Scripts handle empty input gracefully
- **Git errors:** Detection script handles cases where no files changed

**Exit codes:**

- `0`: Success
- `1`: Error occurred (invalid arguments, validation failure, etc.)

---

## Security Considerations

1. **Path traversal prevention:** Business unit names are validated against the allowlist in `business_units.yaml`
2. **Read-only state access:** Output scripts use read-only state operations
3. **No secrets exposed:** Only non-sensitive fields are written to output files
4. **Input validation:** YAML file names and paths are validated before processing

---

## Sample Output

See `output/README.md` for an example of the generated markdown format.
