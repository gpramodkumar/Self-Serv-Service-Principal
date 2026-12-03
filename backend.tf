# This workspace ships with an S3 backend configured by default. Terraform
# cannot make the backend TYPE conditional - there's no way to write one
# file that supports "whichever backend you want" at runtime. If you want a
# different backend (e.g. Azure Storage), replace this whole file with one
# of the examples in backend-examples/ instead of trying to parameterize
# this one. See CONTRIBUTING.md > "Choosing a state backend".
#
# Values are deliberately NOT hardcoded here - partial backend
# configuration lets this file stay generic across forks/environments.
# Copy backend.hcl.example to backend.hcl (gitignored) with your own
# values, then run: terraform init -backend-config=backend.hcl
terraform {
  backend "s3" {
    use_lockfile = true
    acl          = "bucket-owner-full-control"
  }
}
