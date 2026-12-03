# Azure Storage backend

An alternative to the default S3 backend, for teams who'd rather keep
Terraform state in the same cloud as the resources this workspace manages
(Entra ID), or who don't have an S3-compatible bucket / AWS footprint at
all.

## Setup

1. Create (or reuse) a storage account and blob container for Terraform
   state. `azurerm`'s native blob-lease locking covers state locking - no
   separate lock table or `use_lockfile` equivalent is needed.
2. Grant the identities that need to read/write state (your CI identity,
   and any human running Terraform locally) the **Storage Blob Data
   Contributor** role on the container or storage account.
3. Delete the root `backend.tf` and copy `backend.tf.example` from this
   directory to `backend.tf` in its place.
4. Copy `backend.hcl.example` from this directory to `backend.hcl` at the
   repo root and fill in your storage account details.
5. `terraform init -backend-config=backend.hcl`

## Authenticating to the backend

No separate credential-vending script is needed for this backend at all
(the S3 example only needs `hack/state-login.sh`/`.ps1` because AWS has no
equivalent to "just use my already-signed-in Azure CLI session"):

- **Locally:** `az login` (interactive, or `az login --service-principal`
  for a non-interactive identity) is sufficient - the `azurerm` backend
  picks up your Azure CLI session automatically when `use_azuread_auth =
  true`.
- **In CI:** the same OIDC workload identity federation this workspace
  already sets up for the `azuread` provider (see `providers.tf`) can
  authenticate to the backend too - either reuse that same app
  registration's federated credential if its permissions are appropriate,
  or create a second one scoped only to the storage account, following the
  same federated-credential pattern as everything else this repo
  provisions.

If you adopt this backend, you can delete `hack/` entirely - it's specific
to the S3 example.
