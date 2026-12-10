variable "gh_workflow" {
  description = "If this workspace is running in a GitHub Workflow."
  type        = bool
  default     = false
}

# variable "read_write" {
#   description = "If the Vault role sholuld be RW."
#   type        = bool
#   default     = false
# }

# variable "max_duration_seconds" {
#   description = "Maximum duration in seconds for the workflow to run in seconds."
#   type        = number
#   default     = 3600
# }

# variable "managed_network_config" {
#   description = "Configuration for managed networks."
#   type        = any
#   default = {
#     azure = {
#       subnet_ids = []
#       cidrs = []
#     }
#     legacy = {
#       cidrs = []
#     }
#   }
# }

# variable "managed_network" {
#   description = "If the current runner is on a managed network."
#   type        = bool
#   default     = false
# }

# variable "azure_federated_token_file" {
#   description = "The AZURE OIDC token file for federated access."
#   type        = string
#   nullable    = true
#   default     = null
# }

# variable "azure_federated_token_audience" {
#   description = "The AZURE OIDC token audience for federated access."
#   type        = string
#   nullable    = true
#   default     = null
# }

# variable "azure_public_sp_group_id" {
#   description = "Azure public service principal group ID."
#   type        = string
#   nullable    = true
#   default     = null
# }

# variable "azure_public_sp_group_rw_id" {
#   description = "Azure public read write service principal group ID."
#   type        = string
#   nullable    = true
#   default     = null
# }

variable "azure_public_client_id" {
  description = "Client ID of the Azure AD application the azuread provider authenticates as (see providers.tf). Set via TF_VAR_azure_public_client_id or a CI secret - never hardcode a real value here."
  type        = string
  nullable    = true
  default     = null
}

variable "azure_public_tenant_id" {
  description = "Tenant ID of the Azure AD tenant this workspace targets (see providers.tf). Set via TF_VAR_azure_public_tenant_id or a CI secret - never hardcode a real value here."
  type        = string
  nullable    = true
  default     = null
}

# variable "azure_government_sp_group_id" {
#   description = "Azure government service principal group ID."
#   type        = string
#   nullable    = true
#   default     = null
# }

# variable "azure_government_sp_group_rw_id" {
#   description = "Azure government read write service principal group ID."
#   type        = string
#   nullable    = true
#   default     = null
# }

# variable "azure_government_client_id" {
#   description = "Azure government client ID."
#   type        = string
#   nullable    = true
#   default     = null
# }

# variable "azure_government_tenant_id" {
#   description = "Azure government tenant ID."
#   type        = string
#   nullable    = true
#   default     = null
# }

# variable "gcp_credentials_file" {
#   description = "Credentials file path for GCP."
#   type        = string
#   nullable    = true
#   default     = null
# }

# variable "aws_account_lookup" {
#   description = "Map of AWS account aliases to account IDs."
#   type        = map(string)
#   default     = {}
# }

variable "workflow_tags" {
  description = "Tags from the workflow to be set on all resources."
  type        = map(string)
  default     = {}
}

variable "workspace_tags" {
  description = "Tags from the workspace to be set on all resources."
  type        = map(string)
  default     = {}
}

variable "automation_client_id" {
  description = "Client ID of the service principal Terraform authenticates as in CI (see data_sources.tf and CONTRIBUTING.md section 1b). Set via TF_VAR_automation_client_id or a CI secret - never hardcode a real value here."
  type        = string
}
