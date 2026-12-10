# Copy this file to backend.hcl (gitignored - don't commit your real
# values) at the repo root and fill in your own values, then:
#   terraform init -backend-config=backend.hcl
resource_group_name = "Terraform"
storage_account_name = "pramodtfstate"
container_name       = "tfstate"
key                   = "sp-automation/terraform.tfstate"
