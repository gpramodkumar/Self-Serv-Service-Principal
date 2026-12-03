# AWS S3 backend (default)

This is what's active in `backend.tf` at the repo root by default. This
copy exists so you can get back to it easily if you've swapped to a
different backend and want to swap back, and so both options are visible
side by side in one place.

## Setup

1. Create (or reuse) an S3 bucket for Terraform state. Enable versioning.
   `use_lockfile = true` in `backend.tf` uses S3's native state locking
   (Terraform >= 1.10) - no separate DynamoDB lock table is needed.
2. Copy `backend.hcl.example` to `backend.hcl` at the repo root and fill in
   your bucket name, key, and region.
3. `terraform init -backend-config=backend.hcl`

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
  tasks.

Whichever pieces you wire up, the property worth preserving is that both
CI and local developers get credentials scoped to this one state
bucket/key and tied to an identity that can be revoked or rotated through
normal IAM/SSO administration - not a long-lived static AWS access key
pasted or committed anywhere.
