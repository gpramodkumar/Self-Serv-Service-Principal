provider "azuread" {
  environment = "public"
  client_id   = var.gh_workflow ? var.azure_public_client_id : null
  tenant_id   = var.gh_workflow ? var.azure_public_tenant_id : null
  use_oidc    = var.gh_workflow ? true : false
}
