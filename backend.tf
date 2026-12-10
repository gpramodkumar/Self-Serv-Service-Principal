# Default state backend: Azure Storage. This keeps Terraform state in the
# same cloud as the Entra ID resources this workspace manages, and lets CI
# authenticate to both the `azuread` provider and this backend with the
# same GitHub OIDC workload identity federation (see providers.tf and
# CONTRIBUTING.md section 1e) - no storage account access key, and no
# separate secrets broker, anywhere.
#
# use_azuread_auth authenticates via Azure AD: OIDC in CI, `az login`
# locally.
#
# Values are deliberately NOT hardcoded here - partial backend
# configuration lets this file stay generic across forks/environments.
# Copy backend.hcl.example (at the repo root) to backend.hcl (gitignored)
# with your own values, then run: terraform init -backend-config=backend.hcl
#
# Want S3 instead? See backend-examples/aws-s3/README.md - delete this
# file, copy backend-examples/aws-s3/backend.tf.example to backend.tf in
# its place, and backend-examples/aws-s3/backend.hcl.example to
# backend.hcl. See CONTRIBUTING.md section 1d for the full swap procedure.
terraform {
  backend "azurerm" {
    use_azuread_auth = true
  }
}
