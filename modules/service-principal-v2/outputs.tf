output "app" {
  value = {
    name              = azuread_application.main.display_name
    client_id         = azuread_application.main.client_id
    object_id         = azuread_application.main.object_id
    owners_object_ids = local.owners
  }
}

output "sp" {
  value = {
    name      = azuread_service_principal.main.display_name
    client_id = azuread_service_principal.main.client_id
    object_id = azuread_service_principal.main.object_id
  }
}

output "federated_credentials" {
  value = {
    for k, v in azuread_application_federated_identity_credential.main :
    k => {
      display_name  = v.display_name
      credential_id = v.credential_id
    }
  }
}
