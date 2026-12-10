# Azure Storage backend (default)

This is what's active in `backend.tf` at the repo root by default — this
copy exists so you can get back to it easily if you've swapped to a
different backend and want to swap back, and so both options are visible
side by side in one place. It keeps Terraform state in the same cloud as
the Entra ID resources this workspace manages, with no AWS footprint
required at all.

## Setup

1. Create (or reuse) a storage account **and a blob container inside it**
   for Terraform state. Both have to exist before `terraform init` works -
   this backend never creates either one for you, only the state blob
   inside an already-existing container. Skipping the container step
   produces `404 ContainerNotFound: The specified container does not
   exist` on init. Pick a real, dedicated container name (e.g. `tfstate`)
   - don't reuse a reserved, auto-created one like `$logs` (which shows up
   if Storage Analytics logging has ever been enabled on the account): a
   retention policy on `$logs` can silently delete your state file later,
   and it's hidden from the normal container list in the Portal/Storage
   Explorer by default, making it awkward to go check on. `azurerm`'s
   native blob-lease locking covers state locking - no separate lock table
   or `use_lockfile` equivalent is needed.
2. Grant the identities that need to read/write state (your CI identity,
   and any human running Terraform locally) the **Storage Blob Data
   Contributor** role on the container or storage account. See
   `CONTRIBUTING.md` section 1e for the full permissions this workspace's
   automation identity needs overall (this role is just the state-backend
   piece of that) - including two gotchas worth reading before your first
   real run: the IAM role picker lists similarly-named Azure Files roles
   right next to this one, and a correct role assignment can still take a
   few minutes to propagate.
3. Copy `backend.hcl.example` from this directory to `backend.hcl` at the
   repo root (gitignored - never commit your real values) and fill in your
   storage account, resource group, and container details.
4. `terraform init -backend-config=backend.hcl`

If you've deleted the root `backend.tf` and want this backend back, copy
`backend.tf.example` from this directory to `backend.tf` at the repo root.

## Authenticating to the backend

No separate credential-vending script is needed for this backend at all
(the S3 alternative only needs `hack/state-login.sh`/`.ps1` because AWS has
no equivalent to "just use my already-signed-in Azure CLI session"):

- **Locally:** `az login` (interactive, or `az login --service-principal`
  for a non-interactive identity) is sufficient - the `azurerm` backend
  picks up your Azure CLI session automatically when `use_azuread_auth =
  true`.
- **In CI:** the same OIDC workload identity federation this workspace
  already sets up for the `azuread` provider (see `providers.tf`) also
  authenticates to this backend - `apply.yaml`'s and `pull-request.yaml`'s
  built-in `terraform` jobs reuse the same automation Entra ID app and
  federated credentials described in `CONTRIBUTING.md` section 1e, rather
  than needing a separate identity just for state.

## Swapping to S3 instead

See `backend-examples/aws-s3/README.md` - delete the root `backend.tf`,
copy `backend-examples/aws-s3/backend.tf.example` to `backend.tf` in its
place, copy `backend-examples/aws-s3/backend.hcl.example` to `backend.hcl`,
and fill it in. If you make that swap permanent, the built-in Azure/OIDC
`terraform` job in `apply.yaml`/`pull-request.yaml` will need its
`terraform init` step's `-backend-config` flags changed to match (bucket,
key, region instead of resource group/storage account/container), and the
Storage Blob Data Contributor role above no longer applies - see
`CONTRIBUTING.md` section 1d.
