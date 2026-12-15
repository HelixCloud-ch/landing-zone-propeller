# org-delegated-admins

Designates delegated administrator accounts for AWS services in the organization. Runs in the **management account**, one variable per service, with the account ID taken from the pipeline registry.

## What this creates

| Resource | When | Created by |
|---|---|---|
| `aws_securityhub_organization_admin_account` | One per Region in `securityhub_admin_regions`, when `securityhub_admin_account_id` is set | this project |
| `aws_organizations_delegated_administrator` | One, for `backup.amazonaws.com`, when `backup_admin_account_id` is set | this project |

## Services

| Service | Variables | Mechanism | Usual account |
|---|---|---|---|
| Security Hub (CSPM and unified) | `securityhub_admin_account_id`, `securityhub_admin_regions` | Security Hub API, one designation per Region. It also registers the account in Organizations. | Audit (`/accounts.audit.id`) |
| AWS Backup | `backup_admin_account_id` | Generic Organizations registration (`backup.amazonaws.com`): AWS Backup has no designation API of its own. | Backup Administrator (`/accounts.backup-admin.id`) |

An empty or missing account ID means no designation. A registry parameter for an account that
`control-tower-prerequisites` did not create arrives as an empty string, so the project skips
that service.

A service with its own API must not also use the generic registration for the same service: the
two mechanisms conflict.

## Pipeline wiring

The account IDs come from the registry entries that `control-tower-prerequisites` publishes
(a `/` prefix reads one parameter):

```yaml
- project: org-delegated-admins
  source: propeller:org-delegated-admins
  target: management
  inputs:
    - name: /accounts.audit.id
      var: securityhub_admin_account_id
    - name: /accounts.backup-admin.id
      var: backup_admin_account_id
```

Consumer tfvars:

```hcl
region                    = "eu-central-2"
securityhub_admin_regions = ["eu-central-2"]
```

Without the pipeline inputs, set the IDs in tfvars (see `terraform/config.auto.tfvars.example`).

## Add a service

1. Add one variable for the account ID (and one for the Regions if the service designates per
   Region), with the same validations.
2. Add one resource block in `main.tf`: the service's own resource when the provider has one
   (for example `aws_guardduty_organization_admin_account`), or
   `aws_organizations_delegated_administrator` with the service principal.
3. Add one output and the tests.

Existing state addresses do not move. Moving a service later from the generic registration to
its own API replaces the resource: deregister, then designate.

State addresses: `aws_securityhub_organization_admin_account.this["<region>"]` and
`aws_organizations_delegated_administrator.backup[0]`.

## Operational notes

- Trusted access for the service must be on first: `securityhub.amazonaws.com` and
  `backup.amazonaws.com` in the landing-zone project `org-trusted-access`.
- One variable holds one account. Security Hub allows one delegated admin per organization,
  shared by Security Hub CSPM and the unified Security Hub. AWS Backup allows up to five; this
  project designates one. There are no per-tenant admins in one organization.
- The management account cannot be the admin through the generic registration
  (`CANNOT_REGISTER_MASTER_AS_DELEGATED_ADMINISTRATOR`). The Security Hub API accepts it, but
  AWS recommends against it. Do not do this.
- Changing an account ID replaces the designation (deregister, then designate).

Security Hub:

- Designating the admin enables Security Hub in the admin account in each Region.
- Destroy deregisters the admin. The member accounts are disassociated.
- A Security Hub CSPM policy that has the Region in `disable_in_regions` and covers the admin
  account removes the regional admin designation. Terraform then drops the resource from state
  on refresh, but the Organizations registration stays. Deregister it by hand with
  `aws organizations deregister-delegated-administrator`. The next apply designates again.
- The admin sees member findings. Forwarding (EventBridge) is a later project.

AWS Backup:

- The registration lets the admin account monitor backup, copy and restore jobs across the
  organization. It does **not** let it manage backup policies: that also needs a delegation
  policy in Organizations (out of scope). The backup policies stay in the management account
  (`backup-policies`).
- Turn on the Backup setting `isDelegatedAdministratorEnabled` (input `delegated_administrator`
  of `backup-org-settings`), so AWS Backup syncs the delegated admin permissions with
  Organizations. Run `backup-org-settings` before this step.

## What does NOT belong here

- Trusted access: `org-trusted-access` (landing zone).
- Delegation of policy management (`aws_organizations_resource_policy`): not needed now. The
  Security Hub CSPM and backup policies are created and attached from the management account.
- Services that allow several delegated admins (for example CloudFormation StackSets): not
  handled now.
- Security Hub organization configuration (`aws_securityhub_organization_configuration`): with
  CSPM organization policies, governed accounts are associated with the admin automatically.
  Central configuration is mutually exclusive with the policies.
- `aws_securityhub_account`: it would conflict with the CSPM policy in governed accounts. The
  admin designation already enables Security Hub in the admin account.
- Security Hub in the management account (service-linked role).

## References

- [Security Hub: designating a delegated administrator](https://docs.aws.amazon.com/securityhub/latest/userguide/designate-orgs-admin-account.html)
- [AWS Backup: delegated administrator](https://docs.aws.amazon.com/aws-backup/latest/devguide/manage-cross-account.html#backup-delegatedadmin)
- [AWS Organizations: services that work with Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_integrate_services.html)
- [`aws_securityhub_organization_admin_account`](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/securityhub_organization_admin_account)
- [`aws_organizations_delegated_administrator`](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/organizations_delegated_administrator)
