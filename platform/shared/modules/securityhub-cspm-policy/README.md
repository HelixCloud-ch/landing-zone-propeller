# securityhub-cspm-policy

One Organizations policy of type `SECURITYHUB_CSPM_POLICY` and its attachments, created from the
**management account**. The module renders the policy document for its `role` (`baseline` or
`layer`) and keeps the policy and its attachments in AWS.

## What this creates

| Resource | When | Created by |
|---|---|---|
| `terraform_data` | Two: one for the policy (create, delete), one for its content (update in place) | this module |
| `aws_organizations_policy_attachment` | One per `target_ids` item | this module |

The two `terraform_data` resources and the `external` data source stand in for
`aws_organizations_policy` (see below). The attachments are the final resource.

## Why `terraform_data`

The `aws` provider (6.75.0) rejects the policy type `SECURITYHUB_CSPM_POLICY`: it pins an
Organizations SDK older than the release that added the type
([provider issue 51236](https://github.com/hashicorp/terraform-provider-aws/issues/51236),
[SDK bump 51075](https://github.com/hashicorp/terraform-provider-aws/pull/51075)). Until a
provider release ships it, the policy itself uses the AWS CLI **inline** (a `local-exec`
provisioner or the `external` data source). There are no script files. The runner needs `bash`,
the AWS CLI and `jq`.

| Resource | Stands in for | What it does |
|---|---|---|
| `terraform_data.policy` | `aws_organizations_policy` (create, delete) | Creates the policy with its content and tags if no policy has the name. Deletes it on destroy. Replaced when `name` changes. |
| `terraform_data.policy_content` | `aws_organizations_policy` (in-place update) | Reconciles tags and updates the content when it differs. The attachments stay in place. |
| `data.external.policy` | `aws_organizations_policy.this.id` | Looks up the policy ID by name (`list-policies`). Fails the plan if the policy is not found. |
| `aws_organizations_policy_attachment.this[<target>]` | itself | Attaches the policy to each target. Provider resource from day one. |

Every Organizations write retries on `ConcurrentModificationException` and
`TooManyRequestsException`. Values reach the commands only through `environment`, and the data
source gets the name on stdin. The policy name is the identity of the policy.

The attachments use only `policy_id`. The data source depends on `terraform_data.policy`, not on
`terraform_data.policy_content`. So a content change leaves the attachments alone, and a rename
replaces them.

Known limits until the swap:

- Drift of the policy content made outside Terraform is not detected. The attachments have
  drift detection.
- If someone deletes the policy outside Terraform, the data source fails the plan. Fix:
  `terraform apply -replace=module.<name>.terraform_data.policy`.
- A failed provisioner taints its resource. The next apply runs it again (the commands are
  idempotent).
- A rename replaces the policy and its attachments (delete, create, new ID). Security Hub stays
  on, but the accounts are ungoverned for a short time.

## Usage

```hcl
module "baseline" {
  source = "../../../shared/modules/securityhub-cspm-policy"

  name       = "securityhub-cspm-baseline"
  role       = "baseline"
  target_ids = ["r-ab12"]

  regions          = ["eu-central-2"]
  standards        = ["aws-foundational-security-best-practices/v/1.0.0"]
  enabled_controls = ["ACM.1", "IAM.7"]
  parameters = {
    "ACM.1" = { values = { daysToExpiration = 30 } }
    "IAM.7" = { values = { MinimumPasswordLength = 16 }, locked = false }
  }
}

module "layer" {
  source = "../../../shared/modules/securityhub-cspm-policy"

  name       = "securityhub-cspm-prod"
  role       = "layer"
  target_ids = ["ou-ab12-cd34ef56"]

  enabled_controls = ["EC2.19"]
  parameters       = { "IAM.7" = { values = { MinimumPasswordLength = 20 } } }
}
```

`parameters` takes real typed values (`any`). The project passes them decoded, because a typed
`map(object)` variable converts mixed values to strings.

Outputs: `name`, `policy_id`, `content` (rendered JSON) and `target_ids`.

## Validation

The module checks the content of one policy, so a policy from a file and one from a variable get
the same checks:

- `role` is `baseline` or `layer`. A baseline needs `regions`, `standards` and
  `enabled_controls`. A layer sets no `regions` and needs at least one of `standards`,
  `enabled_controls` or `parameters`.
- `target_ids` is not empty. Each is a root, OU or 12-digit account ID.
- Formats of Region, standard and control IDs. Parameter keys are control IDs, each `values` map
  is not empty, and `locked` is a bool.
- The rendered content is at most 10,000 characters (Organizations quota for Security Hub
  policies). A precondition on `terraform_data.policy_content` fails the plan, not the apply.

## Design notes

- **Baseline** locks what children must not change. Regions and the control status use
  `@@none`. Standards and controls use `@@append`: children add, never remove. A parameter is
  locked (`@@none`) by default; `locked = false` allows `@@assign` in children.
- **Layer** only adds: lists use `@@append`, parameters use `@@assign`, and no child
  operators are set. A layer cannot set `regions`. Keys with empty lists are left out.
- The module always renders `default_control_association_status = DISABLED` (allow-list mode).
  AWS rejects `ENABLED` together with `enabled_controls`.
- Not supported: deny-list mode, Region-specific blocks, `@@remove`, a raw JSON escape hatch.
- Organizations silently drops child values that the baseline locks. Check the result with
  `aws organizations describe-effective-policy --policy-type SECURITYHUB_CSPM_POLICY --target-id <account>`.
- At most 10 policies of this type can be attached directly to one root, OU or account.
  Inherited policies do not count.

## Rename

A policy name is `<name>`. Changing it:

- Interim: replaces `terraform_data.policy` and the attachments (see the limits above).
- After the swap: `name` of `aws_organizations_policy` is updated in place (`UpdatePolicy`). The
  ID and the attachments do not change.

If the module address also changes (a project key change), add a `moved` block in the caller:
`moved { from = module.policy["old"]  to = module.policy["new"] }`.

## Swap to the provider resource

Do this when a provider release accepts the policy type. The change stays inside the module
(semver `minor`: no input or output changes).

1. Raise the provider floor to that release.
2. Add `aws_organizations_policy.this` (same `name`, `description`, `content`, `type`, tags) and
   set `local.policy_id = aws_organizations_policy.this.id`. Move the size precondition to it.
3. Delete `terraform_data.policy`, `terraform_data.policy_content` and `data.external.policy`.
   Add a `removed` block for each `terraform_data` with `lifecycle { destroy = false }`, so no
   destroy provisioner runs.
4. Add an `import` block for `aws_organizations_policy.this`. Look the ID up by name with
   `data "aws_organizations_policies"` (filter `SECURITYHUB_CSPM_POLICY`). `import` and `removed`
   in a child module were checked on Terraform 1.17.3, not on 1.14. Raise the Terraform floor if
   1.14 rejects them.
5. The attachments do not change: `policy_id` has the same value.
6. The plan must show one import per policy and no change in AWS. Remove `hashicorp/external`
   from `versions.tf`.

## What does NOT belong here

- Enabling the policy type on the root: the project `org-policy-types`.
- The delegated administrator: managed centrally for all services.
- Resolving OU paths and account names to IDs: the
  [project](../../../projects/securityhub-cspm-policies/README.md) does it.

## References

- [Security Hub CSPM policies in Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_manage_policies_securityhub.html)
- [Managing policies in AWS Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_manage_policies.html)
- [Quotas for AWS Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_reference_limits.html)
