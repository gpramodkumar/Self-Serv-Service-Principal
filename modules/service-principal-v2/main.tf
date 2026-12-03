resource "azuread_application" "main" {
  display_name     = local.formatted_app_name
  sign_in_audience = "AzureADMyOrg"
  description      = "Primary owner: ${var.primary_owner}."
  notes            = var.justification

  prevent_duplicate_names = true

  owners = local.owners

  # Users are allowed to change certain attributes of the application
  # outside of Terraform. Prevent accidental overwrites by ignoring these
  # attributes during updates.
  lifecycle {
    ignore_changes = [
      api,
      app_role,
      device_only_auth_enabled,
      fallback_public_client_enabled,
      feature_tags,
      group_membership_claims,
      identifier_uris,
      logo_image,
      marketing_url,
      oauth2_post_response_required,
      optional_claims,
      password,
      privacy_statement_url,
      public_client,
      required_resource_access,
      service_management_reference,
      sign_in_audience,
      single_page_application,
      support_url,
      tags,
      template_id,
      terms_of_service_url,
      web,
    ]
  }
}

resource "azuread_service_principal" "main" {
  client_id   = azuread_application.main.client_id
  description = "Primary owner: ${var.primary_owner}. Tied to application: ${azuread_application.main.display_name} (object ID: ${azuread_application.main.object_id})"
  notes       = var.justification

  owners = [var.automation_owner]

  account_enabled = var.enable_service_principal

  lifecycle {
    ignore_changes = [
      alternative_names,
      app_role_assignment_required,
      feature_tags,
      login_url,
      notification_email_addresses,
      owners,
      preferred_single_sign_on_mode,
      saml_single_sign_on,
      tags,
      use_existing,
    ]
  }
}

resource "azuread_application_federated_identity_credential" "main" {
  for_each = { for cred in var.federated_identity_credentials : cred.name => cred }

  application_id = azuread_application.main.id
  display_name   = each.value.name
  description    = each.value.description
  audiences      = ["api://AzureADTokenExchange"]
  issuer         = each.value.issuer
  subject        = each.value.subject
}
