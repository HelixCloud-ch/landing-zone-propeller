# securityhub-cspm-policies

Organizations policies of type `SECURITYHUB_CSPM_POLICY`, created and attached from the
**management account**. They enable Security Hub CSPM, its standards, an allow-list of controls
and control parameters in every governed account and Region, and keep them in that state. There
is no home Region, so this works in opt-in Regions such as `eu-central-2`.

## What this creates

| Resource | When | Created by |
|---|---|---|
| `terraform_data` | Two per policy (policy, content): one set when `baseline` is set (`count`) and one set per layer key (`for_each`) | module `securityhub-cspm-policy` |
| `aws_organizations_policy_attachment` | One per target of each policy | module `securityhub-cspm-policy` |

The policy itself is `terraform_data` with inline AWS CLI calls, because the `aws` provider does
not accept the policy type yet. The module README explains this and the swap to the provider
resource. The project has no resource of its own: it resolves inputs and calls the module.

## Baseline and layers

- **Baseline** (one per organization, normally on the root): the mandatory controls for every
  account under its target. It locks the Regions and the allow-list mode. Standards and
  controls can only grow in children. A parameter is locked unless `locked = false`.
- **Layers** (any number): add standards, controls and parameter values on OUs or accounts. A
  layer **adds, never removes**. If the baseline or a parent layer sets a value, a child cannot
  take it away.

Example: the root baseline holds the mandatory controls. A `Prod` layer adds stricter controls. A
`Test` layer adds fewer. One account layer adds one standard to one account. An account under
an OU layer cannot drop a control of that layer, so controls that only some accounts need
belong in account layers.

After every layer change, check the effective policy. Organizations silently drops child
values that the baseline locks (for example a parameter of a locked control):

```sh
AWS_PROFILE=<management-profile> aws organizations describe-effective-policy \
  --policy-type SECURITYHUB_CSPM_POLICY --target-id <account-id>
```

Parameter names are not case-sensitive: the effective policy shows them in lower case.

## Layer sources

A layer comes from the variable `policies`, from a file, or from both for different layers.
Organizations merges the policies of a hierarchy itself, so the project does not merge
documents. One layer is one policy.

- **Variable** `policies`: a map keyed by layer name. Parameter values are JSON strings
  (`values_json`), so numbers, booleans and strings keep their type.
- **Files**: one `<key>.yaml` per layer in `terraform/policies/` of the step overlay (the
  directory is `policies_path`). The file name without `.yaml` is the key. Parameter values are
  plain YAML and keep their YAML type. Quote account IDs in `target_ids` (an unquoted ID with a
  leading zero becomes a number and loses the zero). Quote enum values that look like numbers
  (for example `minRetentionTime: "400"`). Use YAML comments for the reason or the framework clause of each control. A
  missing directory gives no layers. The engine copies every overlay file into the project, so
  the files travel with the step. See `terraform/policies/example-layer.yaml.example` (not
  loaded: wrong suffix).

A layer from a file and the same layer from the variable render the same JSON. A key cannot
be in both sources. Many policies (for example one per framework) are easier to review as
files than as one large tfvars.

```yaml
# terraform/policies/iso27001.yaml
description: ISO 27001 Annex A controls for all workloads
target_ou_paths: [Workloads]
enabled_controls:
  - S3.1 # A.8.3
  - KMS.4 # A.8.24
parameters:
  ACM.1:
    daysToExpiration: 30
```

## Pipeline wiring

Use this project as several steps with separate state: one step with `baseline`, and one step
per group of layers. Split the steps by owner, target or blast radius (for example one
sovereignty step, one ISO 27001 step), not by size. Inside a step, use one file per policy.
Enable the policy type first with the project `org-policy-types`.

```yaml
- project: org-policy-types
  source: propeller:org-policy-types
  target: management
  inputs:
    - var: policy_types
      literal: '["SECURITYHUB_CSPM_POLICY"]'
- project: securityhub-baseline
  source: propeller:securityhub-cspm-policies
  target: management
  depends_on: [org-policy-types]
  inputs:
    - name: "@landing-zone/workload-parameters.ou_ids"
      var: ou_ids
- project: securityhub-iso27001
  source: propeller:securityhub-cspm-policies
  target: management
  depends_on: [securityhub-baseline]
  inputs:
    - name: "@landing-zone/workload-parameters.ou_ids"
      var: ou_ids
```

Wire `@landing-zone/workload-parameters.account_ids` to `workload_account_ids` and
`@landing-zone/accounts.account_ids` to `landing_zone_account_ids` when a policy uses
`target_accounts`. See `terraform/config-baseline.auto.tfvars.example` and
`terraform/config-layers.auto.tfvars.example`.

```hcl
# platforms/<name>/projects/securityhub-baseline/terraform/config.auto.tfvars
region = "eu-central-2"

baseline = {
  regions          = ["eu-central-2"]
  standards        = ["aws-foundational-security-best-practices/v/1.0.0"]
  enabled_controls = ["ACM.1", "IAM.7"]
  parameters = {
    "ACM.1" = { values_json = "{\"daysToExpiration\": 30}" }
  }
}
```

Policy names are `<name_prefix>-baseline` and `<name_prefix>-<layer key>`. The key (variable key
or file name) is part of the policy name and of the state address.

**Policy names must be unique in the organization, across all steps.** The name is the
identity of a policy. If a policy with the same name already exists, the apply adopts it
without an error and overwrites its content. Give each step distinct layer keys or a distinct
`name_prefix`.

## Fields

`baseline` (null creates no baseline; variable only):

- `target_root`: attach to the root (default `true`). Then leave the other target lists empty.
- `target_ou_paths`, `target_accounts`, `target_ids`: other targets. Paths and names resolve
  through the pipeline inputs. IDs are a root, OU or 12-digit account ID.
- `regions`: Regions where the policy applies. Required.
- `standards`: standard IDs, for example `cis-aws-foundations-benchmark/v/5.0.0`. Required.
- `enabled_controls`: allow-list of control IDs, for example `ACM.1`. Required.
- `parameters`: per control ID, `values_json` (a JSON object as a string) and `locked`
  (default `true`).

Layers (variable `policies` or a file):

- `target_ou_paths`, `target_accounts`, `target_ids`: at least one is required.
- `standards`, `enabled_controls`, `parameters`: at least one is required. In the variable,
  `parameters` has only `values_json` per control. In a file, it holds the values directly.
- `description`: optional text of the policy.

Outputs: `baseline_policy_name`, `baseline_policy_id`, `policy_names`, `policy_ids` and
`policy_contents` (rendered JSON, for review).

## Validation

The module checks the content of one policy (formats, required fields, size). The project checks
only what the module cannot know: target names against the pipeline inputs, layer keys, unknown
keys in files, and that at least one policy exists. Those checks are preconditions on the output
`policy_names`, so they fail the plan with the name of the layer. A key that is not a known
field in a layer file (for example `enabled_control`) is an error, not silently ignored.

Limits from [Quotas for AWS Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_reference_limits.html):
a rendered policy has at most 10,000 characters (the plan fails above that), and at most 10
policies of this type are attached directly to one root, OU or account. Inherited policies do
not count, so a root with the baseline has room for 9 more.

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
- **Rename:** a key change changes the state address and the policy name. Add a `moved` block
  in the overlay: `moved { from = module.policy["old"]  to = module.policy["new"] }`. Until the
  provider swap, the rename also replaces the policy and its attachments (delete, create). The
  accounts are ungoverned for a short time. After the swap, the rename is an in-place update.
- **Policy deleted outside Terraform:** the plan fails with "policy ... not found". Run
  `terraform apply -replace='module.policy["<key>"].terraform_data.policy'`.
- **Destroy:** removing a policy detaches it. It does **not** turn Security Hub CSPM off, and
  the policy type stays enabled. To turn it off, put the Region in `disable_in_regions` (not
  exposed, set it by hand with `aws organizations update-policy` on the baseline policy), wait
  until the accounts are "not subscribed", then destroy. The next apply does not revert this
  change until the rendered content, the description or the tags change. Any of these three
  runs `update-policy` again and reverts the manual edit.
- **Drift:** content changes made outside Terraform are not detected until the swap to the
  provider resource. Attachments have drift detection.
- **Runner tools:** `bash`, the AWS CLI and `jq` (as for `backup-org-settings`).

## What does NOT belong here

- Enabling the policy type on the root: the project `org-policy-types`.
- The delegated administrator: managed centrally for all services.
- Unified Security Hub (V2, policy type `SECURITYHUB_POLICY`): a separate service. It does not
  change this configuration and does not enable CSPM by itself.
- Forwarding findings (EventBridge): a later, separate project.
- Deny-list mode, Region-specific blocks and `@@remove` operators: not supported.

## References

- [Security Hub CSPM policies in Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_manage_policies_securityhub.html)
- [Quotas for AWS Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_reference_limits.html)
- [Module README](../../shared/modules/securityhub-cspm-policy/README.md)
- [org-trusted-access](../../../landing-zone/projects/org-trusted-access/README.md)
