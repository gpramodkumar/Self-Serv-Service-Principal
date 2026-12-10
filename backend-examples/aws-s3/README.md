# AWS S3 backend (alternative)

Azure Storage is what's active in `backend.tf` at the repo root by
default (see `backend-examples/azure-storage/`) — this is the alternative,
for teams who'd rather keep Terraform state in AWS, don't want an Azure
footprint for state specifically, or already have S3-based state tooling
they want to reuse.

## Setup

1. Create (or reuse) an S3 bucket for Terraform state. Enable versioning.
   `use_lockfile = true` in `backend.tf.example` uses S3's native state
   locking (Terraform >= 1.10) - no separate DynamoDB lock table is needed.
2. Delete the root `backend.tf` and copy `backend.tf.example` from this
   directory to `backend.tf` in its place.
3. Copy `backend.hcl.example` from this directory to `backend.hcl` at the
   repo root (gitignored) and fill in your bucket name, key, and region.
4. `terraform init -backend-config=backend.hcl`

If you make this swap permanent, **four** workflow files ship with
Azure/OIDC `terraform init` steps by default, not just two:
`apply.yaml`/`pull-request.yaml` (the built-in CI engine) and
`generate-output-json.yaml`/`generate-output-markdown.yaml` (the output
generators, which only ever run `terraform init` to read state - they
never apply). All four need replacing with AWS-equivalent auth (see below)
and S3-flavored `-backend-config` flags (bucket/key/region instead of
resource group/storage account/container).

5. **The two output generators are the easy part — `workflows/` in this
   directory has ready-made AWS versions of both.** Copy
   `workflows/generate-output-json.yaml.example` over
   `.github/workflows/generate-output-json.yaml`, and
   `workflows/generate-output-markdown.yaml.example` over
   `.github/workflows/generate-output-markdown.yaml`, replacing both
   rather than hand-editing the Azure versions. They read three repository
   Variables the Azure versions don't use — `TF_STATE_AWS_ROLE_ARN` (the
   IAM role to assume via OIDC; scope it to read-only on the state
   bucket/key, since these two jobs never apply), `TF_STATE_AWS_REGION`,
   and `TF_STATE_S3_BUCKET` (matching `backend.hcl.example`'s own `bucket`
   field) — set all three as repository Variables the same way the Azure
   ones are set (§1f).
6. **`apply.yaml` and `pull-request.yaml` don't have ready-made AWS
   versions yet** — they need the same two edits (backend-config flags,
   auth step) made by hand for now. See `CONTRIBUTING.md` section 1d for
   exactly what to change.

## Authenticating to the backend

No third-party secrets broker is used anywhere in this example - just
native AWS and GitHub capabilities:

- **CI:** GitHub Actions OIDC straight to an AWS IAM role, via
  `aws-actions/configure-aws-credentials`. Scope the role to only the
  state bucket/key this workspace uses.
- **Local developers:** AWS IAM Identity Center (AWS SSO). Set up two
  permission sets scoped to the state bucket - one read-only, one
  read-write - and a matching profile in each developer's `~/.aws/config`
  (`aws configure sso`), named `tf-state-ro` and `tf-state-rw` by default
  (override via `TF_STATE_AWS_PROFILE_RO` / `TF_STATE_AWS_PROFILE_RW` if
  you name them differently). `hack/state-login.sh` / `.ps1` then just run
  `aws sso login --profile <that profile>` and select it for the current
  shell - see `.vscode/tasks.json`'s `login:state:ro` / `login:state:rw`
  tasks. These scripts, and `hack/` generally, are specific to this
  backend - delete them if you stay on the default Azure Storage backend.

Whichever pieces you wire up, the property worth preserving is that both
CI and local developers get credentials scoped to this one state
bucket/key and tied to an identity that can be revoked or rotated through
normal IAM/SSO administration - not a long-lived static AWS access key
pasted or committed anywhere.
