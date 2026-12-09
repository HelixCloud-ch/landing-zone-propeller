# securityhub-cspm-policy

One Organizations policy of type `SECURITYHUB_CSPM_POLICY` and its attachments, created from the
**management account**. The module renders the policy document for its `role` (`baseline` or
`layer`) and keeps the policy and its attachments in AWS.

## What this creates

| Resource | When | Created by |
|---|---|---|
| `terraform_data` | One for the policy, one for its content, one per `target_ids` item | this module |

The `terraform_data` resources stand in for `aws_organizations_policy` and
`aws_organizations_policy_attachment` (see below).

## Why `terraform_data`

The `aws` provider (6.75.0) rejects the policy type `SECURITYHUB_CSPM_POLICY`: it pins an
Organizations SDK older than the release that added the type
([provider issue 51236](https://github.com/hashicorp/terraform-provider-aws/issues/51236),
[SDK bump 51075](https://github.com/hashicorp/terraform-provider-aws/pull/51075)). Until a
provider release ships it, each `terraform_data` runs the AWS CLI **inline** in a `local-exec`
provisioner. There are no script files. The runner needs `bash`, the AWS CLI and `jq`.

| Resource | Stands in for | What the provisioner does |
|---|---|---|
| `terraform_data.policy` | `aws_organizations_policy` (create, delete) | Finds the policy by name. Creates it if absent. Deletes it on destroy. |
| `terraform_data.policy_content` | `aws_organizations_policy` (content update) | Updates the content in place when it differs. No detach window. |
| `terraform_data.attachment[<target>]` | `aws_organizations_policy_attachment` | Attaches on create, detaches on destroy. |

Every Organizations write retries on `ConcurrentModificationException` and
`TooManyRequestsException`. Values reach the commands only through `environment`. The policy
name is the identity: the policy ID is looked up by name.

Known limits until the swap:

- Drift made outside Terraform is not detected (there is no read).
- The policy ID is not known to Terraform, so the module has no `policy_id` output.
- A failed provisioner taints its resource. The next apply runs it again (the commands are
  idempotent).
- Renaming a policy replaces it (delete, then create).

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

`parameters` takes real typed values (`any`). The project passes them decoded from JSON strings,
because a typed `map(object)` variable converts mixed values to strings.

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

## Swap to the provider resources

Do this when a provider release accepts the policy type. The change stays inside the module
(semver `minor` if no input changes).

1. Raise the provider floor to that release.
2. Replace the three `terraform_data` resources with `aws_organizations_policy.this` (same
   `name`, `description`, `content`, `type`) and `aws_organizations_policy_attachment.this`
   (`for_each = toset(var.target_ids)`).
3. Add a `removed` block per old resource with `lifecycle { destroy = false }`, so no destroy
   provisioner runs.
4. Add `import` blocks. Look the policy up by name with `data "aws_organizations_policies"`
   (filter `SECURITYHUB_CSPM_POLICY`) and `data "aws_organizations_policy"`. Each attachment
   has the ID `<target_id>:<policy_id>`.
5. The plan must show only imports and no change in AWS. Add `policy_id` to the outputs.

## What does NOT belong here

- Enabling the policy type on the root and the delegated administrator: the
  [project](../../../projects/securityhub-cspm-policies/README.md) owns both.
- Resolving OU paths and account names to IDs: the project does it.

## References

- [Security Hub CSPM policies in Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_manage_policies_securityhub.html)
- [Managing policies in AWS Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_manage_policies.html)
