# securityhub-cspm-baseline

One Organizations policy of type `SECURITYHUB_CSPM_POLICY` per step, created and attached from
the **management account**. It enables Security Hub CSPM, its standards, an allow-list of
controls and control parameters in every governed account and Region, and locks what child
policies must not change. There is no home Region, so this works in opt-in Regions such as
`eu-central-2`.

## What this creates

| Resource | When | Created by |
|---|---|---|
| `terraform_data` | Two (policy, content) | module `organizations-policy-cli` |
| `aws_organizations_policy_attachment` | One per target | module `organizations-policy-cli` |

The module `securityhub-cspm-schema` (no resources) types and checks the standards, controls
and parameters first.

The policy itself is `terraform_data` with inline AWS CLI calls, because the `aws` provider does
not accept the policy type yet. When it does, the project moves to the module
`organizations-policy` by changing only the module `source`. That is a replacement (apply, delete
the old policy by hand, apply again): see the procedure in the
[`organizations-policy-cli` README](../../shared/modules/organizations-policy-cli/README.md). The project has no resource of its own: it renders the policy document, resolves the
targets and calls the module once (`module.baseline`).

## The baseline

The baseline holds the mandatory configuration for every account under its target:

- **Regions** (`enable_in_regions`) and the allow-list mode are locked: children cannot change
  them.
- **Standards** and **controls** can only grow in children (`@@append`). The project always
  renders allow-list mode (`default_control_association_status = DISABLED`), so controls that
  AWS releases later stay off until a policy lists them.
- **Parameters** are locked one by one, unless the parameter has `locked = false`. A layer can
  then set the value. The shape (`value` for a scalar, `values` for a list) is described in the
  module [`securityhub-cspm-schema`](../../shared/modules/securityhub-cspm-schema/README.md).

Layers (project [`securityhub-cspm-layers`](../securityhub-cspm-layers/README.md)) add to the
baseline and never remove from it. Run the baseline step **before** the layer steps. A layer
with no baseline above its targets governs no Region and has no effect.

## Root or tenant OU

The project does not look up the organization root. The pipeline gives the targets:

- **Whole organization:** one baseline step with the root ID in `target_ids`, from the
  landing-zone output `root_id` (see "Pipeline wiring").
- **Separate tenants** (for example different owners per OU): one baseline step **per tenant
  OU**, with `target_ou_paths = ["<tenant OU path>"]` (resolved through `ou_ids`) or the OU ID
  in `target_ids`. Each step has its own state and its own `name_suffix`.

At least one of `target_ids`, `target_ou_paths` and `target_accounts` must be set.

## Pipeline wiring

Enable the policy type first with the project `org-policy-types`.

```yaml
- project: org-policy-types
  source: propeller:org-policy-types
  target: management
  inputs:
    - var: policy_types
      literal: '["SECURITYHUB_CSPM_POLICY"]'
- project: securityhub-baseline
  source: propeller:securityhub-cspm-baseline
  target: management
  depends_on: [org-policy-types]
  inputs:
    - name: "@landing-zone/workload-parameters.root_id"
      var: target_ids
      expr: "[$]"
    - name: "@landing-zone/workload-parameters.ou_ids"
      var: ou_ids
```

`workload-parameters.root_id` (from the landing-zone project `workload-ous`) is a string; the
JSONata expression `[$]` turns it into the one-item list that `target_ids` expects. It needs a
landing zone deployed with the framework version that publishes `root_id`. Without it, pass
the ID as a literal: `- var: target_ids` with `literal: '["r-examplerootid111"]'`.

Wire `@landing-zone/workload-parameters.account_ids` to `workload_account_ids` and
`@landing-zone/accounts.account_ids` to `landing_zone_account_ids` when the baseline uses
`target_accounts`. A tenant step sets `name_suffix` from a pipeline literal (for example
`tenant-a`).

```hcl
# platforms/<name>/projects/securityhub-baseline/terraform/config.auto.tfvars
region = "eu-central-2"

regions          = ["eu-central-2"]
standards        = ["aws-foundational-security-best-practices/v/1.0.0"]
enabled_controls = ["ACM.1", "IAM.7"]
parameters = {
  "ACM.1" = { daysToExpiration = { value = 30 } }
  "IAM.7" = { MinimumPasswordLength = { value = 16, locked = false } }
}
```

See `terraform/config.auto.tfvars.example`.

## Inputs and outputs

Inputs: see `terraform/variables.tf`. `region`, `regions`, `standards` and `enabled_controls` are
required, plus at least one target.

Outputs: `policy_name`, `policy_id` and `policy_content` (rendered JSON, for review).

The policy name is `<name_prefix>-baseline[-<name_suffix>]`. `name_prefix` defaults to
`securityhub-cspm`. `name_suffix` is empty by default: the project never generates it. The
pipeline sets it when names must be unique. The plan fails if the composed name is longer than
128 characters.

**Policy names must be unique per policy type in the organization.** The name is the identity of
the policy. If a policy with the same name exists, the apply reuses it and overwrites its
content, without an error. When several baseline steps run in one organization, give each a
distinct `name_prefix` or `name_suffix`.

## Validation

Each rule is checked once. The module `organizations-policy-cli` checks the generic facts (name,
content length, target IDs). The module `securityhub-cspm-schema` checks the standard,
control and parameter formats. The project checks the rest in its variables: Regions, at least
one standard and one control, target rules and target names against the pipeline inputs.
Parameter names, ranges and allowed values are checked by AWS at apply time, with an error that
does not name the parameter. A rendered policy has at most 10,000 characters, and at most 10 policies of this type
can be attached directly to one root, OU or account ([Quotas for AWS
Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_reference_limits.html)).
Inherited policies do not count, so a root with the baseline has room for 9 more.

## Operational notes

- **Prerequisites:** the project `org-policy-types` (policy type enabled on the root), trusted
  access for `securityhub.amazonaws.com` (the landing-zone project `org-trusted-access`) and
  AWS Config recording through Control Tower.
- **Asynchronous apply:** the apply returns when Organizations accepts the policy. Standards
  need about 10 minutes to become `READY` in each account.
- **Management account:** it is covered only if `AWSServiceRoleForSecurityHub` exists there.
- **Delegated administrator:** not managed here. It is managed centrally for all services.
- **Content change:** a change of standards, controls or parameters updates the policy in
  place. The attachments are not touched.
- **Rename:** a change of `name_prefix` or `name_suffix` replaces the policy and its
  attachments (delete, create) while the project uses `organizations-policy-cli`. The accounts
  are ungoverned for a short time. With `organizations-policy`, a rename is an in-place update.
- **Policy deleted outside Terraform:** the plan fails with "policy ... not found". Run
  `terraform apply -replace='module.baseline.terraform_data.policy'`.
- **Destroy:** removing the baseline detaches it. It does **not** turn Security Hub CSPM off, and
  the policy type stays enabled. To turn it off, put the Region in `disable_in_regions` (not
  exposed, set it by hand with `aws organizations update-policy`), wait until the accounts are
  "not subscribed", then destroy. The next apply does not revert this change until the rendered
  content, the description or the tags change. Any of these three runs `update-policy` again
  and reverts the manual edit.
- **Check the result:** Organizations silently drops child values that the baseline locks.
  After any change, check the effective policy:

  ```sh
  AWS_PROFILE=<management-profile> aws organizations describe-effective-policy \
    --policy-type SECURITYHUB_CSPM_POLICY --target-id <account-id>
  ```

- **Drift:** content changes made outside Terraform are not detected until the move to
  `organizations-policy`. Attachments have drift detection.
- **Runner tools:** `bash`, the AWS CLI and `jq` (as for `backup-org-settings`).

## What does NOT belong here

- Standards, controls and parameters for some OUs or accounts only: the project
  [`securityhub-cspm-layers`](../securityhub-cspm-layers/README.md).
- Enabling the policy type on the root: the project `org-policy-types`.
- The delegated administrator: managed centrally for all services.
- Unified Security Hub (V2, policy type `SECURITYHUB_POLICY`): a separate service. It does not
  change this configuration and does not enable CSPM by itself.
- Forwarding findings (EventBridge): a later, separate project.
- Deny-list mode, Region-specific blocks and `@@remove` operators: not supported.

## References

- [Security Hub CSPM policies in Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_manage_policies_security_hub_cspm.html)
- [Quotas for AWS Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_reference_limits.html)
- [Module `organizations-policy-cli`](../../shared/modules/organizations-policy-cli/README.md)
- [Module `organizations-policy`](../../shared/modules/organizations-policy/README.md)
- [org-policy-types](../org-policy-types/README.md)
- [org-trusted-access](../../../landing-zone/projects/org-trusted-access/README.md)
