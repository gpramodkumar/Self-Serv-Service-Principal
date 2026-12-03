# Example business unit using module version 2 (automation_owner-only ownership model).
module "app_registrations_engineering" {
  source = "./modules/service-principal-v2"

  for_each = local.business_unit_yaml_maps["engineering"]

  app_name          = each.value.name
  business_unit     = "engineering"
  environment       = try(each.value.environment, null)
  primary_owner     = each.value.primary_owner
  additional_owners = try(each.value.additional_owners, [])
  justification     = each.value.justification

  federated_identity_credentials = try(each.value.federated_identity_credentials, [])

  # Never change or remove this - it guarantees that the service principal
  # used by Terraform owns the resources it creates.
  automation_owner = data.azuread_service_principal.automation_sp_rw.object_id
}
