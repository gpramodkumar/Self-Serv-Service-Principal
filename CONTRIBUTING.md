# Contributing / maintaining this workspace

`README.md` is for end users who just want to request a service principal via
pull request. This doc is for whoever owns, sets up, or maintains the
automation itself — standing it up in a new org, adding business units,
managing access, and understanding the pieces that aren't visible to an
end user submitting a YAML file.

## 1. Initial setup (new deployment)

This workspace is a generic template, not a ready-to-run deployment —
three things must be supplied before it will work for your organization:

### a. The CI execution engine (the biggest piece)

Every workflow under `.github/workflows/` delegates the actual `terraform
plan`/`apply`/state-management work to external reusable workflows and
actions referenced by org/repo but **not included in this repository**:

- `your-org/gh-workflows-terraform/.github/workflows/tf-workspace-*.yaml` — called
  from `apply.yaml`, `validate.yaml`, `pull-request.yaml`, `state-list.yaml`,
  `state-rm.yaml`, `state-unlock.yaml`, `state-replace-provider.yaml`. This is
  where Terraform actually authenticates, plans, and applies.
- `your-org/gh-action-aws-auth` and `your-org/gh-action-setup-tf` — called
  from `generate-output-json.yaml` and `generate-output-markdown.yaml`.

This repo is the configuration/policy layer on top of that engine, not the
engine itself. To make this template runnable, either write your own reusable
workflows that do the equivalent (OIDC-auth to your cloud, `terraform
init/plan/apply` against your state backend, respecting the locking/
parallelism constraints noted in `apply.yaml`) and point the `uses:` lines at
them, or inline the steps directly into each workflow file if you don't need
to share the logic elsewhere.

### b. Tenant and identity values

| Value | Where it's set | Notes |
|---|---|---|
| `automation_client_id` | Terraform variable (`variables.tf`, consumed in `data_sources.tf`) | Client ID of the service principal Terraform authenticates as in CI. This identity becomes the `automation_owner` of every app registration/service principal the workspace manages — set via `TF_VAR_automation_client_id` or a CI secret, never hardcode it. |
| `azure_public_client_id` / `azure_public_tenant_id` | Terraform variables (`variables.tf`, consumed in `providers.tf`) | Both default to `null`. In CI these need to be injected as `TF_VAR_...` env vars — most likely bundled into whatever `secrets.GH_ACCESS_CONFIG` resolves to inside your own reusable workflow (see 1a). Confirm the actual shape once you've built that workflow. |
| State backend | `backend.tf` + `backend.hcl` (see §1d below) | Ships with an S3 example by default; swap to Azure Storage or another backend via `backend-examples/`. |
| Owner UPN format | `modules/service-principal-v*/locals.tf` + `data_sources.tf` | Owner UPNs from the request YAML are passed straight through to the `azuread_users` lookup, unmodified — this assumes owners are native members of the target tenant. If your tenant invites owners as Entra B2B guests instead, a plain UPN won't resolve; you'll need to add a transformation to the guest format Entra expects (typically `user_domain.com#EXT#@<tenant>.onmicrosoft.com`) before it reaches `data_sources.tf`. The comment in `locals.tf` marks exactly where. |
| Owner email domain(s) | `schemas/service_principal_yaml.schema.json` and `modules/service-principal-v*/locals.tf` (`owner_upn_regex`) | Both validate owner emails against example domains (`@b2b.example.com` / `@corp.example.com`) — the schema enforces it at PR time (CI), the module's variable validation enforces it again at `terraform plan`/`apply` time as a second check. Replace with your own organization's domain(s) in both places — they have to match. (`scripts/detect-changed-apps.sh` does not validate domains itself — it just extracts whatever `primary_owner`/`additional_owners` say, trusting the schema check to have already run.) |

### c. Secrets

- `hack/state-login.sh` / `hack/state-login.ps1` use AWS SSO (AWS IAM
  Identity Center) to reach the S3 state backend — see
  `backend-examples/aws-s3/README.md` for the one-time profile setup. There
  is no static credential to configure here; access is controlled entirely
  through IAM permission sets. **These scripts are specific to the default
  S3 backend example** — see §1d below if you're not using it. Whatever
  mechanism you end up using to reach your state backend, never hardcode a
  credential in version control, obfuscated or not — that defeats the point
  of secret scanning.
- `secrets.GH_ACCESS_CONFIG`, referenced throughout the workflow files, is
  whatever your own reusable workflow (1a) needs to authenticate — define it
  to match what you build.

### d. Choosing a state backend

This repo ships with an S3 backend active by default (`backend.tf` at the
repo root). Terraform cannot make the backend **type** conditional — there
is no way to write a single file that supports "whichever backend you
want" at runtime, so swapping backends means replacing `backend.tf`
wholesale rather than editing a variable.

`backend-examples/` holds a ready-to-use alternative:

- **`backend-examples/aws-s3/`** — a reference copy of what's active by
  default. CI authenticates via GitHub OIDC straight to an AWS IAM role;
  local developers authenticate via AWS SSO. No third-party secrets broker
  is used anywhere in this example.
- **`backend-examples/azure-storage/`** — for teams who'd rather keep
  Terraform state in the same cloud as the Entra ID resources this
  workspace manages, or who have no AWS footprint at all. Authenticates via
  Azure AD (`az login` locally, the same OIDC workload identity federation
  this workspace already uses for the `azuread` provider in CI) — **no
  `hack/` scripts needed** with this option.

To switch: delete the root `backend.tf`, copy the chosen example's
`backend.tf.example` to `backend.tf`, copy its `backend.hcl.example` to
`backend.hcl` (gitignored — holds your real bucket/storage-account values)
and fill it in, then run `terraform init -backend-config=backend.hcl`. If
you add support for a backend that isn't S3 or Azure Storage, add a new
`backend-examples/<name>/` directory following the same pattern rather than
cramming multiple backend types into one file.

If you settle on one backend permanently, delete the example you didn't
use (and, for Azure Storage, delete `hack/` and the AWS-SSO row above —
they genuinely don't apply).

## 2. Adding a new business unit

The automation reads its list of business units from `business_units.yaml`
at both Terraform-apply time and CI-validation time — there's no separate
list to keep in sync. Adding one is:

1. **Add the name to `business_units.yaml`:**
   ```yaml
   business_units:
     - engineering
     - finance
     - your-new-bu
   ```
2. **Create the top-level `<bu>/` directory** with a placeholder file so git
   tracks it even before any request YAML exists (git doesn't track empty
   directories, and Terraform's `fileset()` call in `local.tf` needs the
   directory to exist — an empty directory is fine, a missing one is not):
   ```bash
   mkdir your-new-bu && touch your-new-bu/.do_not_delete
   ```
3. **Create `sp_your-new-bu.tf` at the repo root**, copying the pattern from
   an existing file (`sp_engineering.tf` or `sp_finance.tf`) and choosing a
   module version (see §3 below):
   ```hcl
   module "app_registrations_your-new-bu" {
     source = "./modules/service-principal-v2"

     for_each = local.business_unit_yaml_maps["your-new-bu"]

     app_name          = each.value.name
     business_unit     = "your-new-bu"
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
4. **Run `terraform fmt -recursive` and `terraform validate`** (or the `fmt`
   / `validate` VS Code tasks in `.vscode/tasks.json`) before committing.
5. **Open a PR.** Nothing else needs to change — the schema-validation step
   and the change-detection script (`scripts/detect-changed-apps.sh`) both
   read `business_units.yaml` at runtime rather than hardcoding a BU list, and
   `CODEOWNERS` is a repo-wide wildcard, so no separate update is needed there.

No other file needs to reference the new BU by name. If you find yourself
editing anything other than the three items above to add a business unit,
something has regressed — the whole point of the YAML-driven, `business_units.yaml`-sourced
design is that adding a BU shouldn't touch the validation or detection scripts.

## 3. Choosing between module v1 and v2

`modules/service-principal-v1` and `modules/service-principal-v2` differ in
exactly one place — how SP ownership is managed after creation:

- **v1** sets `owners` on both the `azuread_application` and
  `azuread_service_principal` resources to the full resolved list (every
  human owner from the YAML plus the automation's own identity). Terraform
  actively manages who shows up as an Entra owner.
- **v2** sets `owners` to only the automation's own identity
  (`var.automation_owner`) and adds `owners` to each resource's
  `lifecycle.ignore_changes` list — meaning Terraform sets it once at
  creation and then ignores any drift. Human ownership is expected to be
  managed some other way after that (e.g. a separate access/PIM process).

This repo doesn't document *why* that split exists — it's inferred from
reading the two modules' source, not a stated policy. If you keep both
versions, write down your own org's reasoning for when to use which; if you
only need one model, delete the other module and simplify `sp_<bu>.tf` to
only ever reference it.

## 4. Ongoing maintenance

- The management service principal used by this workspace (`automation_owner`) is
  always added as an owner of every SP it creates. Do not remove it from
  either module.
- The GitHub Actions workflow runs Terraform with `parallelism=1`. This was
  introduced to avoid a concurrency error when deleting SPs with federated
  identity credentials. Apply operations are slower as a result, but change
  sets are small, so the impact is acceptable.
- The `output` branch is managed automatically by the CI/CD pipeline. Do not
  push to it directly. Exception: Dependabot creates separate PRs targeting
  `main` and `output`. Always merge both Dependabot PRs at the same time, or
  `generate-markdown` may fail.
- The `main` and `output` branches are intentionally divergent — never merge
  them together.
- Calls to the Terraform module are isolated per business unit (`sp_<bu>.tf`)
  so you have the option to apply code changes to one BU at a time (by
  editing that file's `source =` to point at a new module path), limiting the
  blast radius of a module change.
- Review AWS SSO / IAM permission-set access periodically the same way
  you'd review any other privileged access — through your identity
  provider's normal access reviews, not by editing the scripts in `hack/`.

## 5. For AI coding agents

`.github/copilot-instructions.md` is a quick-reference aimed at AI coding
assistants working in this repo. If you change the directory structure,
module interface, or YAML schema described in §2–3 above, update that file
too — it's easy for it to drift out of sync with the actual code. Treat it
as documentation that needs the same upkeep as any other doc, not as a
one-time artifact.
