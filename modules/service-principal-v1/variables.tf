variable "app_name" {
  description = "The name of the application to create"
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[a-zA-Z0-9-]+$", var.app_name))
    error_message = "app_name can only contain letters, numbers, and hyphens."
  }
  # 100 characters is an arbitrary limit to prevent excessively long names.
  # The maximum length for an Entra ID application display name is 256 characters,
  # so our absolute limit is 231 characters (256 minus 25 for prefix/bu/suffix).
  validation {
    condition     = length(var.app_name) >= 3 && length(var.app_name) <= 100
    error_message = "app_name must be between 3 and 100 characters."
  }
}

variable "business_unit" {
  description = "The business unit that owns the service principal"
  type        = string
  nullable    = false
  # Note: the business unit is also subject to implicit validation but this is done elsewhere.
  # See the local.tf file in the root of this repo.
}

variable "environment" {
  description = "Optional environment suffix to append to the application name (e.g. dev, prod). Alphanumeric only, up to 10 characters. Defaults to null (no suffix appended)."
  type        = string
  nullable    = true
  default     = null

  validation {
    condition     = var.environment == null || can(regex("^[a-zA-Z0-9]{1,10}$", var.environment))
    error_message = "environment must be alphanumeric only and at most 10 characters."
  }
}

variable "primary_owner" {
  description = "The UPN of the primary Entra ID user owner of the application."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex(local.owner_upn_regex, var.primary_owner))
    error_message = "primary_owner must be formatted as a UPN e.g. username@corp.example.com or username@b2b.example.com"
  }
}

variable "additional_owners" {
  description = "Optional additional Entra ID user UPNs to assign as co-owners of the application, beyond the primary owner."
  type        = set(string)
  nullable    = false
  default     = []

  validation {
    condition     = alltrue([for upn in var.additional_owners : can(regex(local.owner_upn_regex, upn))])
    error_message = "Each additional owner must be formatted as a UPN e.g. username@corp.example.com or username@b2b.example.com"
  }
}

variable "automation_owner" {
  description = "The Object ID of the Entra ID service principal to assign as owner of the application."
  type        = string
  nullable    = false
}

variable "justification" {
  description = "Summary of the service principal's purpose/business justification."
  type        = string
  nullable    = false

  validation {
    condition     = length(var.justification) >= 1 && length(var.justification) <= 1000
    error_message = "justification must be between 1 and 1000 characters."
  }
}

variable "enable_service_principal" {
  description = "Whether to enable the service principal. Defaults to true."
  type        = bool
  nullable    = false
  default     = true
}

variable "federated_identity_credentials" {
  description = "List of federated identity credentials to associate with the application. Optional — omit or leave empty if workload identity federation is not needed."
  type = list(object({
    name        = string
    description = string
    issuer      = optional(string, "https://token.actions.githubusercontent.com")
    subject     = string
  }))
  nullable = false
  default  = []

  validation {
    condition = alltrue([
      for cred in var.federated_identity_credentials :
      can(regex("^[a-zA-Z0-9][a-zA-Z0-9-]*$", cred.name)) &&
      length(cred.name) >= 3 &&
      length(cred.name) <= 120
    ])
    error_message = "Each federated credential name must be 3-120 characters, start with an alphanumeric character, and contain only alphanumeric characters and hyphens."
  }

  validation {
    condition = alltrue([
      for cred in var.federated_identity_credentials :
      (
        can(regex("^https://token\\.actions\\.githubusercontent\\.com$", cred.issuer)) ||
        can(regex("^https://[^/]+\\.oic\\.prod-aks\\.azure\\.com/.*$", cred.issuer))
      ) &&
      length(cred.issuer) <= 600
    ])
    error_message = "Each federated credential issuer must be exactly https://token.actions.githubusercontent.com or start with https://{region}.oic.prod-aks.azure.com, and be no more than 600 characters."
  }

  validation {
    condition = length(var.federated_identity_credentials) == length(
      distinct([for cred in var.federated_identity_credentials : cred.name])
    )
    error_message = "Each federated identity credential must have a unique name."
  }

  validation {
    condition = alltrue([
      for cred in var.federated_identity_credentials :
      length(cred.subject) <= 600
    ])
    error_message = "Each federated credential subject must be no more than 600 characters."
  }
}
