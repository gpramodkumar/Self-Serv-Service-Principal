# Contributing / maintaining this workspace

`README.md` is for end users who just want to request a service principal via
pull request. This doc is for whoever owns, sets up, or maintains the
automation itself — standing it up in a new org, adding business units,
managing access, and understanding the pieces that aren't visible to an
end user submitting a YAML file.

## 1. Initial setup (new deployment)

This workspace is a generic template, not a ready-to-run deployment — a
handful of things must be supplied before it will work for your
organization, covered in §1a–f below:

### Quickstart checklist

Everything below is explained in full in §1a–f. This is the condensed,
in-order version so a new adopter doesn't have to reconstruct the full
setup from scattered prose, or find out about a missing step only when a
run fails:

1. **Leave the CI execution engine as-is, or replace it** (§1a).
   `apply.yaml`/`pull-request.yaml` ship with a real, working Terraform
   engine built in (GitHub OIDC → Azure, against the Azure Storage backend
   that's the default — §1d) — you don't have to write one. It stays
   harmless until step 4 below is done: every `apply`/`plan` run just
   prints a "CI engine not configured" warning and does nothing real, which
   is expected, not a bug. Only replace it if you want a different engine
   (e.g. a shared reusable workflow, or a different cloud).
2. **Create (or identify) the automation Entra ID application**, then grant
   it (§1e):
   - Microsoft Graph **application** permissions `Application.ReadWrite.OwnedBy`
     plus `User.Read.All` (or the narrower `User.ReadBasic.All`), admin-consented.
   - Federated credential #1 — subject `repo:<org>/<repo>:ref:refs/heads/main`
     (used by `apply.yaml`).
   - Federated credential #2 — subject `repo:<org>/<repo>:pull_request`
     (used by `pull-request.yaml`). Each distinct trigger context needs its
     own credential; there's no wildcard subject.
3. **Provision the state backend** (§1d, which has the full checklist —
   file swap, all four workflow files, and permissions, in one place):
   - Azure Storage (the default — matches the built-in engine, no change
     needed in step 1): create the storage account + container, then grant
     the automation app **Storage Blob Data Contributor** on it.
   - S3 instead: follow `backend-examples/aws-s3/README.md` for the AWS-side
     setup, and §1d for everything in this repo that needs updating to match.
4. **Set the GitHub repository Variables** the built-in engine needs to
   authenticate and find your state (Settings → Secrets and variables →
   Actions → **Variables** tab — these are plain variables, not secrets,
   since none of them is a credential by itself under OIDC):
   `AUTOMATION_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`,
   `TF_STATE_RESOURCE_GROUP`, `TF_STATE_STORAGE_ACCOUNT`, `TF_STATE_CONTAINER`
   (§1f). Setting all six is also exactly what flips `apply.yaml`/
   `pull-request.yaml` from the no-op warning to actually running Terraform
   — nothing else to toggle. If you replaced the engine in step 1 with
   something custom, it may need different names — document whatever you
   choose next to the workflow so it isn't only in someone's head.
5. **Set the remaining tenant/identity Terraform values** —
   `automation_client_id`, `azure_public_client_id`, `azure_public_tenant_id` —
   and confirm the owner-UPN handling matches how your tenant invites
   owners (§1b).
6. **Replace the placeholder owner-email domain(s)** in
   `schemas/service_principal_yaml.schema.json` and both modules'
   `locals.tf`/`variables.tf` with your real domain(s) — they have to match
   each other (§1b).
7. **Confirm the repo won't silently block the `output` branch**, and
   replace the placeholder `your-org/sp-automation` URL in
   `output/README.md` (§1f). Easy to miss, because nothing fails loudly
   when this is wrong — the output workflows just quietly stop updating.
8. **Add your business units** (§2) and start submitting request YAML files.

Even with all of the above done correctly, expect your **first real run**
to surface one or two of the errors in §6 ("Troubleshooting your first
real apply") — they're all normal, one-time setup friction (a federated
credential subject that's one character off, an RBAC role that hasn't
propagated yet), not signs something is broken. §6 maps the exact error
text to the fix. Also: triggering the `terraform` job at all requires a
push/PR that actually changes a business-unit request YAML file, not just
the workflow files themselves — `detect-changes` only runs it when it
finds a changed app registration (§1a).

A note on what "already configured" can quietly mean: editing a
`variables.tf` description, or creating a local `backend.hcl` for your own
machine, does **not** configure CI — those either don't get read by
Terraform at all (a description is just documentation) or only affect runs
you trigger locally via `terraform init -backend-config=backend.hcl`. CI is
a separate process with no access to your local filesystem; it only ever
sees the repository Variables/Secrets set in step 4 and whatever the
workflow file itself hardcodes. If a run behaves as if nothing you set
locally took effect, this is almost always why.

Steps 2–7 don't depend on each other, so you can split them across people
(e.g. someone with Entra admin rights does step 2 while someone with repo
admin rights does steps 4 and 7) — but all of them need to be done before
step 1's engine will succeed end to end on a real run.

### a. The CI execution engine

`apply.yaml` and `pull-request.yaml` ship with a real, working Terraform
engine built in — a `terraform:` job that authenticates to Azure via
GitHub OIDC (no stored secret, see §1e), runs `terraform init` against the
Azure Storage backend that's this template's default (§1d), and then
`terraform apply` (in `apply.yaml`) or `terraform plan -lock=false` (in
`pull-request.yaml`). You don't have to write anything to get real
automation out of this template — only the setup in §1b–f.

That job is gated, not unconditional: each workflow computes an
`engine_configured` output (in `detect-changes`'s case for `apply.yaml`, in
`validate`'s case for `pull-request.yaml`) that's `true` only once all six
repository Variables in §1f are set. Two jobs are defined for each
workflow with mutually exclusive `if:` conditions on that output — exactly
one runs per trigger:

- **`engine-not-configured`** (id and name deliberately don't match what
  `generate-output-json.yaml`/`generate-output-markdown.yaml` look for —
  see below) — prints an `::warning::` explaining nothing happened, and
  exits 0. This is what runs on a fresh fork before §1b–f are done.
- **`terraform`**, named **`Terraform Apply`** (in `apply.yaml`) or
  **`Terraform Plan`** (in `pull-request.yaml`) — the real job described
  above. Runs once the six Variables are all set.

**If you replace this job** — to delegate to a shared reusable workflow
instead of inlining the steps, to target a different cloud, or to swap the
backend (§1d) — **keep the id `terraform` and the name `Terraform Apply`
on the apply-side job exactly.** `generate-output-json.yaml` and
`generate-output-markdown.yaml` look for a job matching one of those two
inside the Apply workflow's run to decide whether an apply actually
succeeded (see §1f); rename it and output generation silently keeps
skipping forever instead of erroring. The `pull-request.yaml` side has no
such constraint — name that one however you like.

The other five workflows under `.github/workflows/` — `validate.yaml`,
`state-list.yaml`, `state-rm.yaml`, `state-unlock.yaml`,
`state-replace-provider.yaml` — still only have a stub job (id
`ci-engine-not-configured`) with real steps commented out beneath it,
referencing external reusable workflows by org/repo that **aren't included
in this repository**:

- `your-org/gh-workflows-terraform/.github/workflows/tf-workspace-*.yaml`
- `your-org/gh-action-aws-auth` and `your-org/gh-action-setup-tf` — called
  from `generate-output-json.yaml` and `generate-output-markdown.yaml`.

Extend the same gated, two-job pattern from `apply.yaml` into these if you
need those state-management operations to actually run in CI too — they
aren't needed for the core request → apply flow, so this template doesn't
wire them up by default.

### b. Tenant and identity values

| Value | Where it's set | Notes |
|---|---|---|
| `automation_client_id` | Terraform variable (`variables.tf`, consumed in `data_sources.tf`) | Client ID of the service principal Terraform authenticates as in CI. This identity becomes the `automation_owner` of every app registration/service principal the workspace manages — set via `TF_VAR_automation_client_id` or a CI secret, never hardcode it. See §1e below for the permissions and federated credential it needs. |
| `azure_public_client_id` / `azure_public_tenant_id` | Terraform variables (`variables.tf`, consumed in `providers.tf`) | Both default to `null`. The built-in engine (§1a) already injects these as `TF_VAR_azure_public_client_id`/`TF_VAR_azure_public_tenant_id` env vars in the `terraform` job, sourced from the `AUTOMATION_CLIENT_ID`/`AZURE_TENANT_ID` repository Variables (§1f) — nothing to add here if you're using that engine as-is. If you replace it with your own reusable workflow instead, you'll need to inject these yourself, however that workflow's own secrets/config resolve them. |
| State backend | `backend.tf` + `backend.hcl` (see §1d below) | Ships with Azure Storage active by default; swap to S3 or another backend via `backend-examples/`. |
| Owner UPN format | `modules/service-principal-v*/locals.tf` + `data_sources.tf` | Owner UPNs from the request YAML are passed straight through to the `azuread_users` lookup, unmodified — this assumes owners are native members of the target tenant. If your tenant invites owners as Entra B2B guests instead, a plain UPN won't resolve; you'll need to add a transformation to the guest format Entra expects (typically `user_domain.com#EXT#@<tenant>.onmicrosoft.com`) before it reaches `data_sources.tf`. The comment in `locals.tf` marks exactly where. |
| Owner email domain(s) | `schemas/service_principal_yaml.schema.json` and `modules/service-principal-v*/locals.tf` (`owner_upn_regex`) | Both validate owner emails against example domains (`@b2b.example.com` / `@corp.example.com`) — the schema enforces it at PR time (CI), the module's variable validation enforces it again at `terraform plan`/`apply` time as a second check. Replace with your own organization's domain(s) in both places — they have to match. (`scripts/detect-changed-apps.sh` does not validate domains itself — it just extracts whatever `primary_owner`/`additional_owners` say, trusting the schema check to have already run.) |

### c. Secrets

- The built-in engine (§1a) authenticates entirely via GitHub OIDC → Azure
  AD federated credentials (§1e) — there's no static secret to configure
  for the default Azure Storage backend at all.
- `hack/state-login.sh` / `hack/state-login.ps1` use AWS SSO (AWS IAM
  Identity Center) to reach the **S3 alternative** state backend. There is
  no static credential to configure here either; access is controlled
  entirely through IAM permission sets. **These scripts are specific to the
  S3 backend example** — §1d has the full backend checklist, including
  when to delete `hack/` if you don't end up needing it.
- `secrets.GH_ACCESS_CONFIG`, referenced in the five workflows that still
  delegate to an external reusable workflow (§1a), is whatever that
  workflow needs to authenticate — define it to match what you build if
  you extend the gated pattern into those.

### d. Choosing and switching the state backend

This is the complete checklist for the state backend — what it is today,
how to switch it, every file that needs editing to match, and the
permissions each option needs. Nothing backend-related is explained
anywhere else in this document; everything else that touches the backend
(§1a, §1b, §1c, §1e, §1f) just points back here rather than repeating it.

This repo ships with an Azure Storage backend active by default
(`backend.tf` at the repo root), authenticating via Azure AD — the same
OIDC workload identity federation this workspace already uses for the
`azuread` provider in CI, and `az login` locally. No storage account
access key, and no separate secrets broker, needed. Terraform cannot make
the backend **type** conditional — there is no way to write a single file
that supports "whichever backend you want" at runtime — so switching
backends means replacing `backend.tf` wholesale, plus updating every place
in this repo that hardcodes that backend's own config and auth. That's
everything below.

`backend-examples/` holds both options side by side:

- **`backend-examples/azure-storage/`** — a reference copy of what's
  active by default. Its README has the full one-time Azure-side setup
  (storage account, container).
- **`backend-examples/aws-s3/`** — the alternative, for teams who'd rather
  keep state in AWS, or already have S3-based state tooling they want to
  reuse. Its README has the full one-time AWS-side setup (bucket,
  versioning, IAM role, SSO permission sets). No third-party secrets
  broker is used in this example either — CI authenticates via GitHub
  OIDC straight to an AWS IAM role, local developers via AWS SSO
  (`hack/state-login.sh`/`.ps1`).

**1. Swap the backend file.** Delete the root `backend.tf`, copy the
chosen example's `backend.tf.example` to `backend.tf`, copy its
`backend.hcl.example` to `backend.hcl` (gitignored — holds your real
bucket/storage-account values) and fill it in, then run `terraform init
-backend-config=backend.hcl`. If you add support for a backend that isn't
S3 or Azure Storage, add a new `backend-examples/<name>/` directory
following the same pattern rather than cramming multiple backend types
into one file.

**2. Update all four workflow files that hardcode Azure Storage today.**
This template's automation touches the backend in four separate jobs, and
every one of them needs the same two changes — the `-backend-config` flag
names, and the auth step:

| File | Job | Needs write access to the backend? | S3 version ready-made? |
|---|---|---|---|
| `apply.yaml` | `terraform` (named **Terraform Apply**) | Yes — `terraform apply` persists new state | No — edit by hand |
| `pull-request.yaml` | `terraform` (named **Terraform Plan**) | No — `plan -lock=false` only reads state, never writes it | No — edit by hand |
| `generate-output-json.yaml` | `generate-json` | No — `terraform init` only | **Yes** — `backend-examples/aws-s3/workflows/` |
| `generate-output-markdown.yaml` | `generate-markdown` | No — `terraform init` only | **Yes** — `backend-examples/aws-s3/workflows/` |

For the two output generators, switching to S3 is a copy, not an edit:
`backend-examples/aws-s3/workflows/generate-output-json.yaml.example` and
`generate-output-markdown.yaml.example` are complete, ready-to-use S3
versions — copy each one over its matching file in `.github/workflows/`,
replacing it, then set the three repository Variables they read
(`TF_STATE_AWS_ROLE_ARN`, `TF_STATE_AWS_REGION`, `TF_STATE_S3_BUCKET`) the
same way the Azure ones are set (§1f). No hand-editing needed for these
two, and no reason it shouldn't work the same way for anyone who makes
this swap.

`apply.yaml` and `pull-request.yaml` don't have ready-made S3 versions
yet, so for those two the edits below are still manual:

- **`-backend-config` flags.** Both currently pass Azure Storage's
  argument names in their `terraform init` step —
  `resource_group_name`/`storage_account_name`/`container_name`. Replace
  with your new backend's own argument names (for S3: `bucket`/`key`/
  `region` — see `backend-examples/aws-s3/backend.hcl.example`).
- **Auth step.** Both currently authenticate via Azure OIDC env vars —
  `ARM_CLIENT_ID`/`ARM_TENANT_ID`/`ARM_SUBSCRIPTION_ID`/`ARM_USE_OIDC`. If
  the new backend lives somewhere other than Azure, replace this with auth
  for wherever it does live (for S3: GitHub OIDC straight to an AWS IAM
  role, via `aws-actions/configure-aws-credentials` — see
  `backend-examples/aws-s3/README.md`, and the ready-made generator
  workflows above for a working example of exactly this swap) — unless
  you're only moving Terraform *state* while Entra ID management itself
  stays on Azure AD (the common case; the `azuread` provider's own auth,
  covered in §1e, is separate from backend auth and unaffected either
  way).

**3. Grant the matching permissions.**

- **Azure Storage** (needed by default — skip if you've switched away
  entirely): the **Storage Blob Data Contributor** RBAC role, assigned at
  the storage account or container scope, to both the automation identity
  (CI) and any human running Terraform locally via `az login`. That one
  role covers blob read/write/delete and the lease acquire/release
  operations the `azurerm` backend uses for state locking — no separate
  role is needed for locking. The same single assignment works for all
  four jobs in the table above, including the three that only need read —
  Contributor is a superset of read, so there's no need for a second,
  narrower role unless you specifically want each job scoped to only what
  it uses. Two things trip people up on the first real run:
  - The storage account's **Access control (IAM) → Add role assignment**
    picker lists roles starting with "Storage" for both Blob and File
    services side by side (e.g. "Storage File Data SMB Share..." sits
    right next to "Storage Blob Data Contributor") — they look similar but
    authorize completely different services. Assigning a File role instead
    of the Blob one produces `403 AuthorizationPermissionMismatch` on
    `terraform init` even though a role assignment visibly exists.
  - Even with the correct role, a **fresh role assignment can take several
    minutes to propagate** (Microsoft's own docs say up to ~30 minutes in
    rare cases) before Azure Storage actually honors it — the same
    `AuthorizationPermissionMismatch` error can appear immediately after
    assigning the right role simply because it hasn't propagated yet. Wait
    a few minutes and retry before assuming the role itself is wrong.
  - See `backend-examples/azure-storage/README.md` for the full setup.
- **AWS S3** (only if you've switched to it): an AWS IAM role scoped to
  the state bucket/key, assumed via GitHub OIDC for CI; and, for local
  developers, two AWS SSO (Identity Center) permission sets (read-only and
  read-write) each mapped to a named profile that `hack/state-login.sh`/
  `.ps1` log into. See `backend-examples/aws-s3/README.md` for the full
  setup, including the one-time SSO profile configuration.

**4. Clean up.** Once you've settled on one backend permanently: delete
the `backend-examples/` directory you didn't use, and, if you stayed on
the default Azure Storage backend, delete `hack/` entirely — those
scripts are AWS-SSO-specific and don't apply.

### e. Entra ID and Azure permissions the automation identity needs

The automation identity (`automation_client_id`, §1b above) runs unattended
in CI with no signed-in user, so it authenticates to Microsoft Graph
app-only. It needs enough rights to create and manage *other* app
registrations/service principals — not just manage itself — plus read
access to resolve owner UPNs, but it should never be able to touch an app
registration or service principal it didn't create itself — this workspace
has no legitimate reason to read or modify anything it doesn't own.

**Recommended: `Application.ReadWrite.OwnedBy`**

| Permission | Why it's needed |
|---|---|
| `Application.ReadWrite.OwnedBy` | Create app registrations and service principals, and manage their federated identity credentials and owners. Despite the name, this permission *does* support creating brand-new objects - Microsoft Graph automatically makes the calling identity an owner of anything it creates with it. From then on it can read/update/delete only the objects it owns; it has no access at all to any application or service principal it didn't create. |
| `User.Read.All` (or `User.ReadBasic.All` for a narrower grant) | Resolve `primary_owner`/`additional_owners` UPNs via the `azuread_users` data source in `data_sources.tf`. This one is necessarily tenant-wide - there's no "owned by" equivalent for reading users, since the automation has to look up whichever employee is named as an owner, not just people related to apps it already created. `User.ReadBasic.All` covers basic profile fields (including UPN) and is narrower than `User.Read.All`; fall back to the latter only if the `azuread` provider ends up needing a field `ReadBasic.All` doesn't expose. |

Both are **application** (not delegated) permissions and need Global
Administrator or Privileged Role Administrator consent, once, at setup
time.

**Two separate steps, not one.** In the Portal (App registrations → your
app → API permissions → Add a permission → Microsoft Graph), you have to
pick the **Application permissions** tab specifically — it's easy to land
on **Delegated permissions** instead since both tabs list a permission
called `User.Read.All`/`Application.ReadWrite.OwnedBy`, and a delegated
grant is silently useless here since there's no signed-in user in CI
(client-credentials/app-only auth can only use Application-type grants).
Then, separately, after adding the permission(s), you still have to click
**Grant admin consent for `<tenant>`** near the top of that same page — a
permission sitting there as "Not granted" produces the same symptom as not
having added it at all: the Terraform run gets as far as a data lookup
(typically `azuread_users` resolving an owner's UPN in
`data_sources.tf`) and then fails with `403 Forbidden:
Authorization_RequestDenied: Insufficient privileges to complete the
operation`. If you hit that error, check the Type column says
"Application" (not "Delegated") and the Status column says "Granted for
`<tenant>`" (not "Not granted") for both permissions.

**Deliberately not recommended here: `Application.ReadWrite.All`, or an
Entra directory role like Cloud Application Administrator.** Both exist
and Microsoft Graph does honor the directory-role path as an alternative
to granting `Application.ReadWrite.All` directly - but both grant control
over *every* app registration and service principal in the tenant, not
just the ones this workspace creates. If you specifically want the
automation identity scoped to only what it creates (the usual, safer
choice), use `Application.ReadWrite.OwnedBy` above instead. Only reach for
the broader grant if your tenant has a concrete reason `OwnedBy` doesn't
cover - e.g. you need Terraform to adopt/import pre-existing app
registrations it didn't originally create.

Check the current Microsoft Graph permissions reference for
`applications`/`servicePrincipals` before you consent anything — least-
privilege guidance there is the source of truth, not this doc.

**Setting up the automation identity's own federated credential:**

This is separate from the `federated_identity_credentials` end users
request in their YAML files (those configure credentials on the SPs this
workspace *creates*). The automation identity's own app registration also
needs a federated credential so GitHub Actions can authenticate as it via
OIDC, with no stored secret. Terraform can't create this one for you —
it's how Terraform itself authenticates, so it has to exist before the
first `terraform init` ever runs. Create it once, by hand:

```bash
az ad app federated-credential create --id <automation-app-object-id> --parameters '{
  "name": "github-actions-main",
  "issuer": "https://token.actions.githubusercontent.com",
  "subject": "repo:<your-org>/<your-repo>:ref:refs/heads/main",
  "audiences": ["api://AzureADTokenExchange"]
}'
```

Add one federated credential per GitHub Actions trigger context you
actually use — the `subject` has to match exactly (Azure AD federated
credentials don't support wildcards), so a PR-triggered workflow
(`pull-request.yaml`) needs a second credential with
`"subject": "repo:<your-org>/<your-repo>:pull_request"`. The `<your-repo>`
in every subject is **this repository** (whichever one actually has the
`on:` trigger and requests the OIDC token) — even for the jobs that
delegate to a reusable workflow hosted in a different repo (§1a), GitHub
issues the OIDC token based on the calling repository and ref, not the
called workflow's own repo.

**If you create this through the Azure Portal UI instead of the CLI above**
(App registrations → your app → Certificates & secrets → Federated
credentials → Add credential → GitHub Actions deploying Azure resources):
the wizard asks for Organization, Organization ID, Repository, and
Repository ID, then — once you pick Entity type **Branch** — a separate
**"Based on selection"** field. That field wants the **branch name**
(`main`), not the repository name again, even though it sits right below
fields that already have the repo name in them. Getting this wrong
produces a Subject identifier ending in `ref:refs/heads/<repo-name>`
instead of `ref:refs/heads/main`, and the first time this workflow runs
you'll get an opaque `AADSTS700213: No matching federated identity record
found` error whose "presented assertion subject" ends in `.../main` —
compare that against what the credential's Subject identifier field
actually shows to spot the mismatch. For the `pull_request` credential,
Entity type **Pull request** doesn't have this branch-name field at all,
so it's not a trap there.

This covers Entra ID application permissions only. The separate storage
RBAC role the automation identity also needs (Storage Blob Data
Contributor, by default) is backend-specific, not Entra-specific — it's
covered in full in §1d, along with everything else that changes if you
switch backends.

### f. GitHub repository configuration: Variables, workflow permissions, and the `output` branch

This step is purely GitHub repository settings — nothing here touches
Terraform or Entra ID — but it's easy to skip because the symptoms of
getting it wrong (a silently-skipped output update, a confusing
"Variable not found" style failure deep in a run) don't point back here
obviously.

**Repository Variables.** `apply.yaml` and `pull-request.yaml`'s built-in
engine (§1a) reads these via `${{ vars.<NAME> }}`, which means **GitHub
repository Variables** (Settings → Secrets and variables → Actions →
**Variables** tab), not Secrets — none of them is a credential by itself,
since the actual authentication is OIDC-based (§1e):

| Variable | Value |
|---|---|
| `AUTOMATION_CLIENT_ID` | Client ID (Application ID) of the automation Entra ID app from §1e. |
| `AZURE_TENANT_ID` | Your Entra tenant ID. |
| `AZURE_SUBSCRIPTION_ID` | The Azure subscription that holds (or will hold) the Terraform state storage account. |
| `TF_STATE_RESOURCE_GROUP` | Resource group containing the state storage account. |
| `TF_STATE_STORAGE_ACCOUNT` | Name of the storage account holding Terraform state. |
| `TF_STATE_CONTAINER` | Blob container inside that storage account where the state file lives (the container itself, not a path inside it — Terraform's `azurerm` backend addresses the actual state file with its own `key`, which `apply.yaml` already sets to `sp-automation/terraform.tfstate`). |

These six are also exactly what each workflow's `engine_configured` output
checks (§1a) — `detect-changes` computes it in `apply.yaml`, `validate`
computes it in `pull-request.yaml`, both with the same expression: all six
`vars.*` non-empty. There's no separate switch to flip from "no-op
warning" to "really runs Terraform" — setting the last of these six
Variables *is* the switch, on the next run.

If you replaced the built-in engine with something of your own, these
exact names don't matter — but *some* equivalent set of Variables/Secrets
will, so document whatever names you chose next to the `uses:`/inlined
block that reads them, the same way this table does, and make sure
whatever you gate on still behaves the same way (no-op until fully
configured, real once it is). This matters even if you only swapped the
*backend* to S3 (§1d) and kept everything else — `engine_configured`'s
expression still checks these exact six Azure variable names, so if you
hand-edit `apply.yaml`/`pull-request.yaml` to authenticate to AWS instead,
also update that expression to check whatever variables your new auth
step actually uses, or the gate can never flip to "configured" and every
run will silently no-op forever.

**Three more Variables, only needed if you've copied in the ready-made S3
versions of the output generators (§1d):**

| Variable | Value |
|---|---|
| `TF_STATE_AWS_ROLE_ARN` | ARN of the AWS IAM role `generate-output-json.yaml`/`generate-output-markdown.yaml` assume via GitHub OIDC. Scope it to read-only on the state bucket/key — these two jobs never apply. |
| `TF_STATE_AWS_REGION` | AWS region the state bucket lives in. |
| `TF_STATE_S3_BUCKET` | Name of the S3 bucket holding Terraform state — matches `backend.hcl.example`'s own `bucket` field. |

These three are independent of the six above and of `engine_configured` —
they only matter to the two output-generator workflows, not to whether
`apply.yaml`/`pull-request.yaml` runs.

**Workflow permissions (needed for the `output` branch).** The `output`
branch is created and updated automatically — `generate-output-json.yaml`
and `generate-output-markdown.yaml` each run `git checkout -b output`
(only if the branch doesn't exist yet) followed by `git push -f origin
output` after a successful apply. You don't create this branch yourself,
and you don't need to. But two repository settings can silently block
that push even though the workflow YAML itself requests
`permissions: contents: write` at the job level:

- **Settings → Actions → General → Workflow permissions** must be set to
  "Read and write permissions" (not the default "Read repository
  contents permission" on some orgs/repos). A job's own `permissions:`
  block can only *narrow* what the repository-level default already
  allows, never broaden it — if the default is read-only, `contents:
  write` in the YAML is overridden and the push fails.
- **Branch protection rules** that apply to `output` (directly, or via a
  wildcard pattern that happens to match it) can reject the force-push the
  same way they'd reject any other force-push. If you protect branches by
  wildcard, either exclude `output` or don't require PR review/status
  checks on it — it's bot-managed and never has a PR opened against it
  under normal operation.

Both of these fail "quietly" in the sense that nothing in the `apply`
workflow itself errors — the apply can succeed while the separate
output-generation workflow fails afterward, so check that workflow's own
run status (not just the apply's) the first time you test end to end.

**Placeholder URL.** `output/README.md` currently points at
`https://github.com/your-org/sp-automation/tree/output/output/` as a
worked example — replace `your-org/sp-automation` with your actual
`<org>/<repo>` once you know it, so the link in that file is real.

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

## 5. Troubleshooting your first real apply

Even with §1a–f all done correctly, the very first real run against a new
Entra tenant/Azure subscription tends to surface one or two of these —
they're one-time setup friction, not bugs in this template. Each is listed
in the order it's likely to appear (auth → storage → Graph), with the
exact error text to match against:

**`AADSTS700213: No matching federated identity record found for
presented assertion subject '...:ref:refs/heads/main'`**
The federated credential's subject doesn't match what GitHub actually
sent. If you created it through the Azure Portal's wizard, the most common
cause is the **"Based on selection"** field under Entity type **Branch**
holding the repository name instead of the branch name (`main`) — see
§1e. Compare the subject the error says was *presented* (ends in
`.../main` for a push to main) against the credential's own Subject
identifier field (visible on its edit page) to confirm the mismatch.

**`403 AuthorizationPermissionMismatch` on `terraform init` /
"listing blobs"**
The identity authenticated fine (you're past the step above) but doesn't
have blob data-plane permission. Two causes, in order of likelihood:
(1) the role assigned is a similarly-named but wrong one — the IAM picker
lists Azure *Files* roles (e.g. "Storage File Data SMB Share...") right
next to **Storage Blob Data Contributor**, and only the latter is correct
here; (2) the right role was just assigned and hasn't propagated yet —
wait a few minutes (Microsoft's docs say up to ~30 in rare cases) and
retry before assuming the role itself is wrong. See §1d.

**`404 ContainerNotFound: The specified container does not exist`**
The storage account exists but the blob container named in
`TF_STATE_CONTAINER` doesn't. This backend never creates the container for
you — only create it manually first (Portal, or `az storage container
create --name <name> --account-name <account> --auth-mode login`). See
`backend-examples/azure-storage/README.md`.

**`403 Forbidden: Authorization_RequestDenied: Insufficient privileges to
complete the operation`, from a `data "azuread_users" "owners"` block**
The automation app doesn't have working Graph read access to resolve the
owner UPN(s) in the request YAML. Check, on the app's API permissions
page: `User.Read.All` (or `User.ReadBasic.All`) is listed under the
**Application permissions** tab specifically (not Delegated — easy to
pick the wrong tab, and a delegated grant does nothing for app-only CI
auth), and its Status column says **"Granted for `<tenant>`"**, not "Not
granted" — adding the permission and clicking **Grant admin consent** are
two separate steps, and missing the second one produces this exact error.
See §1e.

If you hit something not listed here, the usual next move is the same one
that diagnosed all of the above: re-run with `gh run view <run-id> --repo
<org>/<repo> --log-failed` (or `--log` if nothing's marked failed) and
read the actual error text, rather than guessing from the job name alone.

## 6. For AI coding agents

`.github/copilot-instructions.md` is a quick-reference aimed at AI coding
assistants working in this repo. If you change the directory structure,
module interface, or YAML schema described in §2–3 above, update that file
too — it's easy for it to drift out of sync with the actual code. Treat it
as documentation that needs the same upkeep as any other doc, not as a
one-time artifact.
