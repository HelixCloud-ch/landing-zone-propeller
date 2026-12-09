# organizations-policy

One AWS Organizations policy of any type and its attachments, created from the **management
account**. The module does not know the policy type or its document: the caller renders
`content` as a JSON string, as for `aws_organizations_policy`.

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
the AWS CLI and `jq`. The same code serves every policy type, so every caller gets the swap
below with one module change.

| Resource | Stands in for | What it does |
|---|---|---|
| `terraform_data.policy` | `aws_organizations_policy` (create, delete) | Creates the policy with its content and tags if no policy of the `type` has the `name`. Deletes it on destroy. Replaced when `name` or `type` changes. |
| `terraform_data.policy_content` | `aws_organizations_policy` (in-place update) | Reconciles tags and updates the content when it differs. The attachments stay in place. |
| `data.external.policy` | `aws_organizations_policy.this.id` | Looks up the policy ID by name and type (`list-policies`). Fails the plan if the policy is not found. |
| `aws_organizations_policy_attachment.this[<target>]` | itself | Attaches the policy to each target. Provider resource from day one. |

Every Organizations write retries on `ConcurrentModificationException` and
`TooManyRequestsException`. Values reach the commands only through `environment` and the
data source `query`, never through the command text.

The attachments use only `policy_id`. The data source depends on `terraform_data.policy`, not on
`terraform_data.policy_content`. So a content change leaves the attachments alone, and a rename
replaces them.

Known limits until the swap:

- The policy is found **by name and type**. If a policy of that type with that name already
  exists, the module reuses it and overwrites its content, without an error. Two callers with the
  same `name` and `type` share one policy. Give every caller a distinct name.
- Drift of the policy content made outside Terraform is not detected. The attachments have
  drift detection.
- If someone deletes the policy outside Terraform, the data source fails the plan. Fix:
  `terraform apply -replace=module.<name>.terraform_data.policy`.
- A failed provisioner taints its resource. The next apply runs it again (the commands are
  idempotent).
- A rename (or a `type` change) replaces the policy and its attachments (delete, create, new
  ID). The targets are ungoverned for a short time.

## Usage

```hcl
module "policy" {
  source = "../../../shared/modules/organizations-policy"

  name               = "securityhub-cspm-baseline"
  description        = "Security Hub CSPM baseline managed by propeller."
  type               = "SECURITYHUB_CSPM_POLICY"
  content            = jsonencode(local.document)
  max_content_length = 10000
  target_ids         = ["r-ab12"]
  tags               = { team = "platform" }
}
```

Inputs: see `variables.tf`. `max_content_length` is set by the caller because the Organizations
limit differs per policy type. Outputs: `policy_id`, `name`, `type` and `target_ids`.

## Validation

The module checks generic facts only, so every caller gets the same checks at plan time:

- `name` is 1 to 128 characters. `description` is 1 to 512 characters.
- `type` is upper case with underscores. The API rejects an unknown type.
- `content` is valid JSON, and at most `max_content_length` characters when that is set.
- `target_ids` is not empty. Each is a root, OU or 12-digit account ID.

The callers check the document (formats, required fields) and resolve names to IDs.

## Swap to the provider resource

Do this when a provider release accepts the policy type. The change stays inside the module
(semver `minor`: no input or output changes).

1. Raise the provider floor to that release.
2. Add `aws_organizations_policy.this` (`name`, `description`, `type`, `content`, tags) and set
   `local.policy_id = aws_organizations_policy.this.id`.
3. Delete `terraform_data.policy`, `terraform_data.policy_content` and `data.external.policy`.
   Add a `removed` block for each `terraform_data` with `lifecycle { destroy = false }`, so no
   destroy provisioner runs.
4. Add an `import` block for `aws_organizations_policy.this`. Look the ID up by name with
   `data "aws_organizations_policies"` (filter `var.type`). `import` blocks in a child
   module need [hashicorp/terraform#38352](https://github.com/hashicorp/terraform/pull/38352)
   (Terraform 1.16). Terraform 1.14 rejects them, so the swap raises the Terraform floor to at
   least that release. Also check
   [hashicorp/terraform#39024](https://github.com/hashicorp/terraform/issues/39024) (non-literal
   `id` in `import`), because the ID comes from a data source.
5. The attachments do not change: `policy_id` has the same value.
6. The plan must show one import per policy and no change in AWS. Remove `hashicorp/external`
   from `versions.tf`.

After the swap, `name` is updated in place (`UpdatePolicy`), so a rename keeps the ID and the
attachments. If the module address also changes (a key change in the caller), add a `moved`
block in the caller.

## What does NOT belong here

- A policy document or any policy-type logic: the calling project renders `content`.
- Resolving OU paths and account names to IDs: the calling project does it (for example
  [`securityhub-cspm-baseline`](../../../projects/securityhub-cspm-baseline/README.md) and
  [`securityhub-cspm-layers`](../../../projects/securityhub-cspm-layers/README.md)).
- Enabling the policy type on the root: the project `org-policy-types`.
- The delegated administrator: managed centrally for all services.

## References

- [Managing policies in AWS Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_manage_policies.html)
- [Quotas for AWS Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_reference_limits.html)
