#Requires -Version 7
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# Logs in via AWS IAM Identity Center (AWS SSO) and selects which AWS CLI
# profile Terraform should use for state access. Expects two profiles to
# already exist in your AWS CLI config - one scoped to a read-only IAM
# permission set, one to a read-write permission set - so access level is
# enforced by AWS IAM, not by anything this script does. See
# backend-examples/aws-s3/README.md for one-time setup.

if (-not (Get-Command aws -ErrorAction SilentlyContinue)) {
  Write-Error "'aws' is not on the PATH"; exit 1
}

$mode = $env:TF_STATE_MODE ?? 'ro'
if ($mode -eq 'rw') {
  $awsProfile = $env:TF_STATE_AWS_PROFILE_RW ?? 'tf-state-rw'
} else {
  $awsProfile = $env:TF_STATE_AWS_PROFILE_RO ?? 'tf-state-ro'
}

Write-Host "Logging in to AWS SSO for profile '$awsProfile'..." -ForegroundColor Cyan
aws sso login --profile $awsProfile

$env:AWS_PROFILE = $awsProfile
Write-Host "AWS_PROFILE set to '$awsProfile'. Run Terraform from this same shell (or set `$env:AWS_PROFILE = '$awsProfile'` in the shell you'll run it from)." -ForegroundColor Cyan
