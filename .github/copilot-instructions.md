# Terraform Workspace: Microsoft Entra ID Service Principal Automation

## Repository Overview

This is a **Terraform IaC workspace** that manages Microsoft Entra ID (formerly Azure AD) application registrations and service principals for the YourTenant tenant. Terraform itself runs via GitHub Actions in normal operation, but local `terraform plan`/`apply` against the real state backend is supported too — see `backend-examples/` for which backend is active and how local auth works for it (it differs by backend: the default S3 example uses `hack/state-login.sh`/`.ps1`, the Azure Storage alternative just uses `az login`).

For the authoritative, human-maintained process on initial setup, adding a business unit, and ongoing maintenance, see [`CONTRIBUTING.md`](../CONTRIBUTING.md). This file is a quick-reference for AI coding agents working in this repo — if the two ever disagree, `CONTRIBUTING.md` and the actual code are correct, not this file.

**Repository Stats:**
- **Language:** HCL (Terraform)
- **Terraform Version:** ~> 1.11
- **Primary Provider:** `hashicorp/azuread` ~> 3.7
- **Backend:** Pluggable — ships with S3 active by default; see `backend-examples/` for the Azure Storage alternative (backend type can't be made conditional in Terraform, see `CONTRIBUTING.md` §1d)
- **Size:** Small-to-medium (single-purpose workspace with modular structure)

## Project Architecture

### Core Module Pattern

The provisioning logic lives in `modules/service-principal-v1/` and
`modules/service-principal-v2/` — both reusable Terraform modules that create
Entra ID app registrations and service principals. They differ only in how
SP ownership is managed after creation (see `CONTRIBUTING.md` §3). Don't
assume v1 is "legacy" and safe to ignore — both are live and in use.

### Directory Structure

```
<business-unit>/                # YAML definition files, one top-level dir per BU (e.g., engineering/, finance/)
modules/service-principal-v1/   # Reusable module, ownership managed directly by Terraform
modules/service-principal-v2/   # Reusable module, ownership set once then left alone
sp_<business-unit>.tf           # Root-level module invocations per business unit
business_units.yaml             # Source of truth for which business units exist
output/<business-unit>/         # Generated output files for credentials/metadata (output branch only)
```

### Data Flow

1. **Input:** YAML files in each top-level `<business-unit>/` directory define service principal requirements
2. **Business unit list:** `business_units.yaml` is the single source of truth for which `<business-unit>/` directories exist — not hardcoded in `local.tf` or anywhere else
3. **Processing:** `local.tf` reads `business_units.yaml` and builds a per-BU map of parsed YAML; root-level `sp_<business-unit>.tf` files invoke a module via `for_each` over that map
4. **Module:** `modules/service-principal-v1/` or `v2/` creates the Entra resources
5. **Output:** Credentials/metadata written to `output/<business-unit>/` directories on the `output` branch (not `main`)

### YAML File Structure

Each YAML file represents one service principal request. This must match
`schemas/service_principal_yaml.schema.json` exactly — it has
`additionalProperties: false`, so an unlisted field fails validation:

```yaml
name: <app-name>                    # Required, 3-100 chars, lowercase alphanumeric + hyphens
environment: <optional-suffix>      # Optional, alphanumeric only, up to 10 chars (e.g. dev, prod)
primary_owner: user1@b2b.example.com       # Required, single UPN, @b2b.example.com or @corp.example.com
additional_owners:                  # Optional
  - user2@corp.example.com
justification: >-                   # Required, 1-1000 chars, business purpose
  Description of why this service principal is needed
federated_identity_credentials:     # Optional, for OIDC workload identity federation
  - name: github-actions-main
    description: GitHub Actions deploy from the main branch
    subject: repo:my-org/my-repo:ref:refs/heads/main
```

There is no `redirect_uris` field — check `schemas/service_principal_yaml.schema.json` before assuming a field exists.

## Critical Terraform Practices

### Formatting & Validation

**Always run before committing:**
```bash
terraform fmt -recursive    # Auto-format all .tf files
terraform validate          # Validate configuration syntax
```

These commands are available as VS Code tasks: `fmt` and `validate`.

### Naming Conventions

Service principals follow a strict naming pattern enforced by the module:
```
org-app-<business-unit>-<app-name>
org-app-<business-unit>-<app-name>-<environment>  # when environment is set
```
- `environment` is optional; when provided it is appended lowercased
- All names are automatically lowercased
- Maximum display name length: 231 characters (Azure limit is 256 - 25 for prefix/bu)

### Owner UPN Formatting

`modules/service-principal-v*/data_sources.tf` passes `primary_owner` /
`additional_owners` from the request YAML straight to the `azuread_users`
lookup, unmodified. This assumes owners are native members of the target
tenant — do not add a guest-UPN transformation here unless the repo is
being adapted for a tenant where owners are invited as Entra B2B guests
(see the comment in `locals.tf` and `CONTRIBUTING.md` for what that would
involve). Don't "helpfully" reintroduce UPN reformatting without that
context — it was deliberately removed.

## Common Development Tasks

### Adding a New Service Principal (end-user request)

1. Create a YAML file in the top-level `<business-unit>/` directory (e.g., `my-app.yaml`)
2. Open a pull request — do not edit any `.tf` file for this

### Adding a New Business Unit (maintainer task)

Do not improvise this — follow `CONTRIBUTING.md` §2 exactly. In short: add
the name to `business_units.yaml`, create the `<bu>/` directory with a
placeholder file, create `sp_<bu>.tf` from the existing pattern in
`sp_engineering.tf`/`sp_finance.tf`, run `terraform fmt -recursive` and
`terraform validate`. Nothing else needs to change — the validation and
change-detection workflows read `business_units.yaml` dynamically.

### Module Invocation Pattern

Each `sp_<business-unit>.tf` file follows this pattern (copy it exactly,
don't invent field names):

```hcl
module "app_registrations_<bu>" {
  source = "./modules/service-principal-v2"   # or v1 - see CONTRIBUTING.md §3

  for_each = local.business_unit_yaml_maps["<bu>"]

  app_name          = each.value.name
  business_unit     = "<bu>"
  environment       = try(each.value.environment, null)
  primary_owner     = each.value.primary_owner
  additional_owners = try(each.value.additional_owners, [])
  justification     = each.value.justification

  federated_identity_credentials = try(each.value.federated_identity_credentials, [])

  # Never change or remove this - it guarantees that the service principal
  # used by Terraform owns the resources it creates.
  automation_owner = data.azuread_service_principal.automation_sp_rw.object_id
}
```

### Provider Authentication

- **GitHub Actions:** OIDC workload identity federation, `use_oidc = true` (`providers.tf`)
- **Local development/debugging:** depends on the active backend. With the default S3 example, `hack/state-login.sh` / `.ps1` log in via AWS SSO and select the right AWS CLI profile. With the Azure Storage example, `az login` is sufficient — no separate script. Either way, this is only for reaching Terraform state; it does not replace the `azuread` provider's own OIDC auth
- **Tenant:** Public cloud (YourTenant tenant) — single tenant, see `providers.tf`

## Files to Avoid Editing

- `backend.tf` - Pre-configured for the active state backend (see `backend-examples/` to swap backends — don't try to parameterize this file to support multiple backend types at once)
- `versions.tf` - Locked to specific provider versions
- `providers.tf` - OIDC configuration for GitHub Actions
- `.terraform.lock.hcl` - Must be committed but not manually edited
- `<business-unit>/*` YAML files (e.g. `engineering/*.yaml`, `finance/*.yaml`) are for humans to edit only. Agents may not edit these files directly unless a human specifically requests agentic assistance to produce a new file or edit an existing file. NEVER delete these files.

## Files to Edit When...

- **Supporting new business units:** see `CONTRIBUTING.md` §2 — do NOT just edit `local.tf`, it reads the BU list from `business_units.yaml`
- **Modifying module behavior:** `modules/service-principal-v1/*.tf` and/or `modules/service-principal-v2/*.tf` — check whether the change belongs in one version or both
- **Changing validation rules:** `schemas/service_principal_yaml.schema.json` (authoritative, enforced in CI) — keep `modules/service-principal-v*/locals.tf`'s `owner_upn_regex` (enforced again at `terraform plan`/`apply` via `variables.tf`'s validation blocks) in sync with it. `scripts/detect-changed-apps.sh` does not validate domains itself, so it needs no change here.

## Linting & Security

Available VS Code tasks:
- `tflint:init` - Initialize TFLint plugins
- `tflint` - Run Terraform linter
- `trivy` - Run security scanner for misconfigurations

Configuration files:
- TFLint: `.tflint.hcl`
- Trivy: `trivy.yaml`

## Important Constraints

1. **Immutable names:** Service principal names follow strict formatting; custom naming not allowed
2. **Single tenant:** All resources created in the YourTenant tenant only
3. **Module versioning:** When changing module behavior in a breaking way, add a new version (`service-principal-v3`, etc.) rather than making a breaking change to an existing module that other business units already depend on
4. **Never hardcode secrets:** including obfuscated ones (e.g. encoding a credential as a byte array to dodge secret scanning) — `hack/state-login.sh`/`.ps1` reach the state backend via AWS SSO specifically so there's no static credential to hardcode in the first place; don't reintroduce one
