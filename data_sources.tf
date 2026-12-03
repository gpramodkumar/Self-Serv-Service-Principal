# The IaC service principal's client ID is the identity Terraform runs as in
# CI. It owns every application/service principal this workspace creates
# (see modules/service-principal-v*/main.tf). Set it via TF_VAR_automation_client_id
# or a .tfvars file - never hardcode it in version control.
data "azuread_service_principal" "automation_sp_rw" {
  client_id = var.automation_client_id
}
