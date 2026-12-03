data "azuread_users" "owners" {
  user_principal_names = local.all_human_owner_upns
}
