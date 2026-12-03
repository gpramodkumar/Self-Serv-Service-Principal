#! /usr/bin/env bash
set -euo pipefail

# Logs in via AWS IAM Identity Center (AWS SSO) and selects which AWS CLI
# profile Terraform should use for state access. Expects two profiles to
# already exist in ~/.aws/config - one scoped to a read-only IAM permission
# set, one to a read-write permission set - so access level is enforced by
# AWS IAM, not by anything this script does. See
# backend-examples/aws-s3/README.md for one-time setup.

for cmd in aws; do
  if ! command -v "${cmd}" &>/dev/null; then
    echo "${cmd} is not on the PATH" >&2; exit 1
  fi
done

mode="${TF_STATE_MODE:-ro}"
if [ "${mode}" = "rw" ]; then
  aws_profile="${TF_STATE_AWS_PROFILE_RW:-tf-state-rw}"
else
  aws_profile="${TF_STATE_AWS_PROFILE_RO:-tf-state-ro}"
fi

echo "Logging in to AWS SSO for profile '${aws_profile}'..." >&2
aws sso login --profile "${aws_profile}"

export AWS_PROFILE="${aws_profile}"
echo "AWS_PROFILE set to '${aws_profile}'. Run Terraform from this same shell (or export AWS_PROFILE=${aws_profile} in the shell you'll run it from)." >&2
