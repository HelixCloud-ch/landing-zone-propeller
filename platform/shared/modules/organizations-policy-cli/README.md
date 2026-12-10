# organizations-policy-cli

One AWS Organizations policy of any type and its attachments, created from the **management
account** with inline AWS CLI calls. **Interim module**, only for policy types that the `aws`
provider does not accept yet. For every other type use
[`organizations-policy`](../organizations-policy/README.md): it has the same inputs and
outputs. The module does not know the policy type or its document: the caller renders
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
the AWS CLI and `jq`. When the provider accepts the type, the callers move to
`organizations-policy` (see the end of this README).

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

Known limits of this module:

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
  source = "../../../shared/modules/organizations-policy-cli"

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

## Move to `organizations-policy`

When a provider release accepts the policy type, raise the provider floor of
`organizations-policy` to that release, and change the module `source` in the caller from
`organizations-policy-cli` to `organizations-policy`. No other input changes.

This is a **replacement with downtime**, and one apply is not enough. When the `source`
changes, the `terraform_data` blocks are no longer in the configuration, so **their destroy
provisioners do not run** and the old policy stays in AWS (Terraform rule: a destroy-time
provisioner runs only while its resource block is in the configuration). The plan shows:

- `aws_organizations_policy_attachment.this[<target>]`: replaced (`policy_id` changes). The
  provider detaches the old policy.
- `terraform_data.policy`, `terraform_data.policy_content`: destroyed in state only.
- `aws_organizations_policy.this`: created. `CreatePolicy` fails with
  `DuplicatePolicyException`, because the old policy with the same name still exists.

Procedure per step (verified with a local simulation of the two modules, not against AWS):

1. Change the `source` and run the apply. It detaches the old policy from every target, then
   fails with `DuplicatePolicyException`. From now on the targets have no policy of this type:
   Security Hub CSPM stays on, but nothing corrects drift.
2. Delete the old policy by hand. It is detached, so `delete-policy` works:

   ```sh
   AWS_PROFILE=<management-profile> aws organizations list-policies \
     --filter <TYPE> --query "Policies[?Name=='<name>'].Id" --output text
   AWS_PROFILE=<management-profile> aws organizations delete-policy --policy-id <id>
   ```

3. Run the apply again. It creates the policy and the attachments.

Alternative: detach and delete the old policies by hand before step 1; then one apply is
enough. Run the procedure in a maintenance window, one step at a time, baseline first.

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
