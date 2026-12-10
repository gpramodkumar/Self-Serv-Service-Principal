locals {
  # Owner UPNs (primary_owner / additional_owners from the request YAML) are
  # used exactly as submitted, with no reformatting - this assumes owners
  # are native members of the target tenant. If you're deploying this to a
  # tenant where owners are invited as Entra B2B guests instead, a UPN like
  # user@domain.com won't resolve directly against that tenant: Entra
  # expects guest users to be looked up in a transformed guest UPN format
  # (typically user_domain.com#EXT#@<tenant>.onmicrosoft.com). If that's
  # your situation, add that transformation back in here before it's passed
  # to the azuread_users data source in data_sources.tf - see
  # CONTRIBUTING.md.
  owner_upn_regex = "^[a-zA-Z0-9._%+-]+@(arcnodellc\\.onmicrosoft\\.com)$"

  # Merge primary_owner and additional_owners into a single flat list
  all_human_owner_upns = concat([var.primary_owner], tolist(var.additional_owners))

  owners = flatten([data.azuread_users.owners.object_ids, var.automation_owner])

  # Fixed prefix for all app names set by policy
  app_name_prefix = "org-app"
  # Add the BU name to the prefix
  app_name_prefix_with_bu = "${local.app_name_prefix}-${var.business_unit}"
  # Combine all the bits to form the app's full name; optionally append environment suffix
  full_app_name = var.environment != null ? "${local.app_name_prefix_with_bu}-${var.app_name}-${var.environment}" : "${local.app_name_prefix_with_bu}-${var.app_name}"
  # Make sure the name is all lower case
  formatted_app_name = lower(local.full_app_name)
}
