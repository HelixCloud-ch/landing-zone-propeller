# organizations-policy

One AWS Organizations policy of any type and its attachments, created from the **management
account** with the provider resource `aws_organizations_policy`. The module does not know the
policy type or its document: the caller renders `content` as a JSON string.

## What this creates

| Resource | When | Created by |
|---|---|---|
| `aws_organizations_policy` | Always | this module |
| `aws_organizations_policy_attachment` | One per `target_ids` item | this module |

## Relation to `organizations-policy-cli`

[`organizations-policy-cli`](../organizations-policy-cli/README.md) has the same inputs and
outputs and does the same job with inline AWS CLI calls, for policy types that the `aws`
provider does not accept yet (for example `SECURITYHUB_CSPM_POLICY` up to provider 6.75.0). A
caller moves from one to the other by changing only the module `source`. That change is a
replacement, not an in-place swap: follow the procedure in the CLI module README.

Use this module for every type that the provider accepts (for example `BACKUP_POLICY`,
`TAG_POLICY`, `SERVICE_CONTROL_POLICY`). For `SECURITYHUB_CSPM_POLICY`, the provider floor in
`versions.tf` must be raised to the first release that accepts the type
([provider issue 51236](https://github.com/hashicorp/terraform-provider-aws/issues/51236)).

## Usage

```hcl
module "policy" {
  source = "../../../shared/modules/organizations-policy"

  name               = "backup-daily"
  description        = "Daily backup plan managed by propeller."
  type               = "BACKUP_POLICY"
  content            = jsonencode(local.document)
  max_content_length = 10000
  target_ids         = ["ou-ab12-abcd1234"]
  tags               = { team = "platform" }
}
```

Inputs: see `variables.tf`. `max_content_length` is set by the caller because the
Organizations limit differs per policy type. Outputs: `policy_id`, `name`, `type` and
`target_ids`.

`content` is a JSON string. For SCPs and RCPs the caller can build it with
`data "aws_iam_policy_document"` (`.json`). Declarative and management policy types (Backup,
tag, Security Hub, ...) use inheritance operators such as `@@assign`, which that data source
cannot express: render them with `jsonencode`.

## Validation

The same generic checks as the CLI module, at plan time:

- `name` is 1 to 128 characters. `description` is 1 to 512 characters.
- `type` is upper case with underscores. The provider and the API reject an unknown type.
- `content` is valid JSON, and at most `max_content_length` characters when that is set.
- `target_ids` is not empty. Each is a root, OU or 12-digit account ID.

## Operational notes

- **Name:** unique per policy type in the organization. `CreatePolicy` fails with
  `DuplicatePolicyException` when a policy of the type already has the name.
- **Rename:** `name` is updated in place. If the module address changes in the caller (for
  example a `for_each` key), add a `moved` block in the caller.
- **Content and tags:** updated in place. The attachments stay.
- **Drift:** content, tags and attachments have drift detection.

## What does NOT belong here

- A policy document or any policy-type logic: the calling project renders `content`.
- Resolving OU paths and account names to IDs: the calling project does it.
- Enabling the policy type on the root: the project `org-policy-types`.

## References

- [aws_organizations_policy](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/organizations_policy)
- [Managing policies in AWS Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_manage_policies.html)
- [Quotas for AWS Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_reference_limits.html)
