# Entra ID Service Principal Automation

> 🛑 **WARNING:** Service principals created through this workflow have real access in Entra ID. Test this end-to-end in a non-production tenant before pointing it at anything that matters, and confirm with your security/IDAM team that it matches your organization's policies.

This repository provides a YAML-based self-service interface for requesting Entra ID service principals in the YourTenant tenant. Submit a pull request with a YAML file — automation handles the rest.

**Out of scope:** FedRAMP, GovCloud and any tenant other than the one this workspace targets.

> This README covers requesting, modifying, and deleting a service principal as an end user. Setting this repo up for a new organization, adding a new business unit, or other maintenance tasks are covered in [`CONTRIBUTING.md`](CONTRIBUTING.md) instead.

## READ FIRST

> ⚠️ **IMPORTANT - BEFORE YOU CREATE SERVICE PRINCIPALS**: Please read and understand your organization's architecture decision record on service principals vs. managed identities (link it here). Creating a service principal is considered a **last resort**. Always use managed identities when possible. When asking for a service principal, you'll need to explain why you can't use a managed identity.

## Table of Contents

- [Entra ID Service Principal Automation](#entra-id-service-principal-automation)
  - [READ FIRST](#read-first)
  - [Table of Contents](#table-of-contents)
  - [How It Works](#how-it-works)
  - [Creating a Service Principal](#creating-a-service-principal)
    - [YAML Template](#yaml-template)
    - [Field Reference](#field-reference)
    - [Federated Identity Credentials](#federated-identity-credentials)
    - [Display Name Format](#display-name-format)
  - [Modifying a Service Principal](#modifying-a-service-principal)
  - [Deleting a Service Principal](#deleting-a-service-principal)
  - [Viewing Your Service Principal's Details](#viewing-your-service-principals-details)
  - [What next?](#what-next)

## How It Works

1. Fork this repository (or your organization's copy of it)
2. Navigate to `<your-business-unit>/`
3. Create, edit, or delete YAML files as needed
4. Push changes to your fork and open a pull request
5. Automated checks validate your YAML; security and ops teams do separate reviews and merge
6. The service principal is created (or updated/deleted) automatically

> ℹ️ This repository does not manage secrets. Service principal credentials must be obtained separately via the Azure Portal or CLI.

## Creating a Service Principal

- **One YAML file per SP** — multiple files in a single PR are fine
- **File extension must be `.yaml`** (`.yml` is not processed)
- **Filename should match the `name` field** inside the file, e.g., `my-app.yaml`

### YAML Template

```yaml
---
name: my-service-principal
environment: dev/test/qa/uat/prod/etc. # optional
primary_owner: user1@b2b.example.com
additional_owners: # optional
  - user2@corp.example.com
  - user3@corp.example.com
justification: >-
  Explain why you can't use a managed identity and need a
  service principal instead. Describe the business purpose.
  This explanation will be stored in the SP's notes field.
```

To configure **federated identity credentials** (e.g., for GitHub Actions OIDC), add the optional `federated_identity_credentials` list:

```yaml
---
name: my-service-principal
primary_owner: user1@b2b.example.com
justification: >-
  Explain why you can't use a managed identity and need a
  service principal instead. Describe the business purpose.
  This explanation will be stored in the SP's notes field.
federated_identity_credentials:
  - name: github-actions-main
    description: GitHub Actions deploy from the main branch
    issuer: https://token.actions.githubusercontent.com
    subject: repo:my-org/my-repo:ref:refs/heads/main
  - name: github-actions-prod-env
    description: GitHub Actions deploy to the prod environment
    issuer: https://token.actions.githubusercontent.com
    subject: repo:my-org/my-repo:environment:prod
```

### Field Reference

| Field | Required | Requirements | Valid Examples |
|-------|----------|-------------|----------------|
| `name` | Yes | 3-100 characters, lowercase alphanumeric and hyphens only, no consecutive hyphens | `my-sp`, `data-pipeline-01` |
| `environment` | No | Alphanumeric only, up to 10 characters. Appended (lowercased) to the service principal name. | `dev`, `prod`, `staging` |
| `primary_owner` | Yes | Single UPN ending in `@b2b.example.com` or `@corp.example.com`. Must be a human (not system) account. Designates the accountable owner. | `jdoe@b2b.example.com` |
| `additional_owners` | No | YAML list of UPNs ending in `@b2b.example.com` or `@corp.example.com`. Must be human (not system) accounts. | `- jsmith@corp.example.com` |
| `justification` | Yes | 1-1000 characters describing business purpose | See template above |
| `federated_identity_credentials` | No | List of federated credential objects — see [Federated Identity Credentials](#federated-identity-credentials) | See section below |

> ℹ️ **Note on environment:** All service principals created here are in a prod environment (the YourTenant tenant) and should be considered prod resources even if you set the optional environment input to a non-prod value such as "dev", "QA", etc. The environment is simply part of the service principal's name, but the value you set doesn't affect how the service principal is managed.

> ℹ️ **Note on owners:** Entra ID treats all owners equally — `primary_owner` and `additional_owners` are both added as owners of the SP. The distinction exists to satisfy your organization's policy requirement that every service account has exactly one designated accountable owner.

### Federated Identity Credentials

Federated identity credentials enable workload identity federation, allowing external systems (e.g., GitHub Actions, Kubernetes) to authenticate as this app registration without managing secrets.

Each entry in the `federated_identity_credentials` list has the following fields:

| Field | Required | Requirements |
|-------|----------|-------------|
| `name` | Yes | 3-120 characters, must start with alphanumeric, alphanumeric and hyphens only. Must be unique per app. |
| `issuer` | No | HTTPS URL of the external OIDC identity provider. Defaults to `https://token.actions.githubusercontent.com`. Up to 600 characters. |
| `subject` | Yes | Subject claim from the external token identifying the specific workload. 1-600 characters. |
| `description` | Yes | Human-readable description. Up to 600 characters. |

> ⚠️ **Issuers are restricted to a vetted allowlist.** If you have a legitimate need for an issuer not on the list, open an issue in this repository rather than setting it manually through the Azure Portal or CLI.

**Common issuers:**

| Provider | `issuer` value |
|----------|---------------|
| GitHub Actions | `https://token.actions.githubusercontent.com` |
| Azure Kubernetes Service | `https://{region}.oic.prod-aks.azure.com/...` |

**GitHub Actions subject format:**

| Trigger | `subject` value |
|---------|----------------|
| Branch push (`main`) | `repo:<org>/<repo>:ref:refs/heads/main` |
| Environment (`prod`) | `repo:<org>/<repo>:environment:prod` |
| Tag | `repo:<org>/<repo>:ref:refs/tags/<tag>` |
| Pull request | `repo:<org>/<repo>:pull_request` |

### Display Name Format

The SP display name is generated automatically — you cannot set it directly.

Without `environment`:
```
org-app-<bu>-<name>
```

With optional `environment`:
```
org-app-<bu>-<name>-<environment>
```

The business unit (`<bu>`) is derived from the folder where your YAML file lives.

## Modifying a Service Principal

Edit the YAML file and open a pull request. You can safely change:

- `environment` suffix
- `primary_owner` and `additional_owners`
- `justification`
- `federated_identity_credentials`

The SP is updated in place — its client ID and object ID remain the same.

> ⚠️ **Do not rename the YAML file.** Renaming a file causes Terraform to delete and recreate the service principal, resulting in new UUIDs and loss of any manual configurations. If you need to rename the SP itself, be aware that the file name and SP name will diverge permanently.

## Deleting a Service Principal

Delete the corresponding YAML file and open a pull request.

> ⚠️ **Deletion is disruptive:**
>
> - The SP becomes unusable immediately, which can cause downtime in dependent applications.
> - A new SP with the same name will have different client ID and object ID values.
> - Any manual configurations not tracked in this repository will be lost.

## Viewing Your Service Principal's Details

After your PR is merged and the pipeline completes, a summary file is generated with the SP's display name, object ID, owners, and other metadata.

**Location:** [output/ directory](https://github.com/your-org/sp-automation/tree/output/output) on the `output` branch

## What next?

By design, this automation only manages a small number of things that can be configured on a service principal. If you're an owner of a service principal, you have the ability to customize it using the Azure Portal, Azure CLI, PowerShell, etc. Always be mindful of security as service principals are sensitive resources. You're encouraged to confer with a member of the security or IDAM teams before making changes.

To request Entra API permissions, open a request through your organization's internal service catalog/ITSM tool (link it here). Select whatever request type your organization uses for modifying an existing application registration.

---

Looking to set this repo up, add a business unit, or do other maintenance? See [`CONTRIBUTING.md`](CONTRIBUTING.md).
