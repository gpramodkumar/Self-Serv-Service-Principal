# hack/

`state-login.sh` / `state-login.ps1` are local-developer convenience
scripts for the default S3 backend example
(`backend-examples/aws-s3/`). They log in via AWS IAM Identity Center (AWS
SSO) and select which pre-configured AWS CLI profile Terraform should use
for state access - see `.vscode/tasks.json` (`login:state:ro` /
`login:state:rw`) for how they're invoked. They are not used by CI; CI
authenticates independently (see `CONTRIBUTING.md`).

See `backend-examples/aws-s3/README.md` for the one-time AWS SSO profile
setup these scripts expect.

**If you switch to the Azure Storage backend example
(`backend-examples/azure-storage/`), you don't need this folder at all** -
`az login` plus Azure AD OIDC federation covers both local and CI auth with
no separate script. See `backend-examples/azure-storage/README.md`.
