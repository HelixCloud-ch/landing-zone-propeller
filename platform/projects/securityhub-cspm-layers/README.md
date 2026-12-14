# securityhub-cspm-layers

Any number of additive Organizations policies of type `SECURITYHUB_CSPM_POLICY` per step,
created and attached from the **management account** on OUs or accounts. A layer adds
standards, controls and control parameter values on top of the baseline. There is no home
Region, so this works in opt-in Regions such as `eu-central-2`.

## What this creates

| Resource | When | Created by |
|---|---|---|
| `terraform_data` | Two (policy, content) per layer | module `organizations-policy-cli` |
| `aws_organizations_policy_attachment` | One per target of each layer | module `organizations-policy-cli` |

The policy itself is `terraform_data` with inline AWS CLI calls, because the `aws` provider does
not accept the policy type yet. When it does, the project moves to the module
`organizations-policy` by changing only the module `source`. That is a replacement (apply, delete
the old policies by hand, apply again): see the procedure in the
[`organizations-policy-cli` README](../../shared/modules/organizations-policy-cli/README.md). The project has no resource of its own: it normalizes the layers, renders one document
per layer, resolves the targets and calls the module with `for_each` (`module.layer["<key>"]`).

## Add, never remove

A layer **adds, never removes**. It never sets Regions and never locks a parameter. If the
baseline or a parent layer sets a value, a child cannot take it away.

**A layer with no baseline above its targets has no effect.** The layer sets no Region, so the
effective policy governs no Region there (Regions in neither list stay ungoverned). One step
cannot see the policies of other steps, so the project cannot check this. Run the baseline
([`securityhub-cspm-baseline`](../securityhub-cspm-baseline/README.md)) first, and after the
first apply of a layer check the effective policy of an account under its target:

```sh
AWS_PROFILE=<management-profile> aws organizations describe-effective-policy \
  --policy-type SECURITYHUB_CSPM_POLICY --target-id <account-id>
```

Organizations also drops silently the child values that the baseline locks (for example a
parameter of a locked control), so run this check after every layer change. Parameter names are
not case-sensitive: the effective policy shows them in lower case.

Example: the root baseline holds the mandatory controls. A `Prod` layer adds stricter controls. A
`Test` layer adds fewer. One account layer adds one standard to one account. An account under an
OU layer cannot drop a control of that layer, so controls that only some accounts need belong in
account layers.

## Layer sources

A layer comes from the variable `policies`, from a file, or from both for different layers.
Organizations merges the policies of a hierarchy itself, so the project does not merge
documents. One layer is one policy.

- **Variable** `policies`: a typed map of layer key to layer object.
- **Files**: one `<key>.yaml` per layer in `terraform/policies/` of the step overlay (the
  directory is `policies_path`). The file name without `.yaml` is the key. Quote account IDs in
  `target_ids` (an unquoted ID with a leading zero becomes a number and loses the zero). Use
  YAML comments for the reason or the framework clause of each control. A missing directory
  gives no files. The engine copies every overlay file into the
  project, so the files travel with the step. See
  `terraform/policies/example-layer.yaml.example` (not loaded: wrong suffix).

Both sources go through the shared module
[`securityhub-cspm-schema`](../../shared/modules/securityhub-cspm-schema/README.md), which
types and checks standards, controls and parameters. So a layer from a file and the same layer
from the variable render the same JSON, and a wrong type in a file fails the plan with the file
key in the message (`module.schema["<key>"]`). A key cannot be in both sources. Many policies (for example
one per framework) are easier to review as files than as one large tfvars.

```yaml
# terraform/policies/iso27001.yaml
description: ISO 27001 Annex A controls for all workloads
target_ou_paths: [Workloads]
enabled_controls:
  - S3.1 # A.8.3
  - KMS.4 # A.8.24
parameters:
  ACM.1:
    daysToExpiration: { value: 30 }
  EC2.18:
    authorizedTcpPorts: { values: [443, 8443] }
```

Layer fields (variable and file are the same):

- `target_ou_paths`, `target_accounts`, `target_ids`: at least one is required. Paths and names
  resolve through the pipeline inputs. IDs are a root, OU or 12-digit account ID.
- `standards`, `enabled_controls`, `parameters`: at least one is required. `parameters` maps
  control ID to parameter name to `{ value = <scalar> }` or `{ values = [<list>] }`. A layer has
  no `locked`: only the baseline locks, and a layer changes only the parameters that the baseline
  leaves unlocked.
- `description`: optional text of the policy.

In a file, an unknown top-level field (for example `enabled_control`) is an error. In the
variable, Terraform drops an unknown attribute of a typed object without an error, so check the
field names in tfvars. A misspelled parameter field (`valeu`) is reported in both sources.

## Pipeline wiring

Use this project as several steps with separate state. Split the steps by owner, target or blast
radius (for example one sovereignty step, one ISO 27001 step), not by size. Inside a step, use
one file per policy. Enable the policy type first with `org-policy-types`, then run the baseline.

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
    - name: "@landing-zone/workload-parameters.ou_ids"
      var: ou_ids
- project: securityhub-iso27001
  source: propeller:securityhub-cspm-layers
  target: management
  depends_on: [securityhub-baseline]
  inputs:
    - name: "@landing-zone/workload-parameters.ou_ids"
      var: ou_ids
```

Wire `@landing-zone/workload-parameters.account_ids` to `workload_account_ids` and
`@landing-zone/accounts.account_ids` to `landing_zone_account_ids` when a layer uses
`target_accounts`. In a multi-tenant organization, run one layer step per tenant, each with its
own `name_suffix` (a pipeline literal, for example `tenant-a`).

```hcl
# platforms/<name>/projects/securityhub-iso27001/terraform/config.auto.tfvars
region = "eu-central-2"

policies = {
  "workloads-prod" = {
    target_ou_paths  = ["Workloads/Prod"]
    enabled_controls = ["EC2.19", "RDS.3"]
    parameters       = { "IAM.7" = { MinimumPasswordLength = { value = 20 } } }
  }
}
```

See `terraform/config.auto.tfvars.example`.

## Naming and keys

The policy name is `<name_prefix>-<layer key>[-<name_suffix>]`. `name_prefix` defaults to
`securityhub-cspm`. `name_suffix` is empty by default: the project never generates it. The
pipeline sets it when names must be unique. The key (variable key or file name) is lowercase
letters, digits and hyphens, and it cannot be `baseline`. The plan fails if a composed name is
longer than 128 characters.

The key is part of the policy name **and** of the state address `module.layer["<key>"]`.

**Policy names must be unique per policy type in the organization, across all steps.** If a
policy with the same name exists, the apply reuses it and overwrites its content, without an
error. Give each step distinct layer keys, `name_prefix` or `name_suffix`.

Outputs, maps by layer key: `policy_names`, `policy_ids` and `policy_contents` (rendered JSON,
for review).

## Validation

Each rule is checked once. The module `organizations-policy-cli` checks the generic facts of
each policy (name, content length, target IDs). The module `securityhub-cspm-schema` checks the
standard, control and parameter formats of every layer. The project checks the rest, as
preconditions on the output `policy_names`: layer keys, the same key in both sources, unknown
fields and target types in files, target names against the pipeline inputs, at least one target
and one content field per layer, no `locked` in a layer, and the length of composed names for
file keys. The policy module call runs only when all checks pass, so the plan reports the check,
not the module errors that would follow. The length of names for variable keys is checked by a
validation on `name_suffix`. Parameter names, ranges and allowed values are checked by AWS at
apply time, with an error that does not name the parameter.

A rendered policy has at most 10,000 characters, and at most 10 policies of this type can be
attached directly to one root, OU or account ([Quotas for AWS
Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_reference_limits.html)).
Inherited policies do not count.

## Operational notes

- **Prerequisites:** the project `org-policy-types`, a baseline step, trusted access for
  `securityhub.amazonaws.com` (the landing-zone project `org-trusted-access`) and AWS Config
  recording through Control Tower.
- **Asynchronous apply:** the apply returns when Organizations accepts the policy. Standards
  need about 10 minutes to become `READY` in each account.
- **Content change:** updates the policy in place. The attachments are not touched.
- **Rename:** a key change changes the state address and the policy name. Add a `moved` block
  in the overlay: `moved { from = module.layer["old"]  to = module.layer["new"] }`. While the
  project uses `organizations-policy-cli`, the rename also replaces the policy and its
  attachments (delete, create). The accounts lose the layer for a short time. With
  `organizations-policy`, the rename is an in-place update.
- **Policy deleted outside Terraform:** the plan fails with "policy ... not found". Run
  `terraform apply -replace='module.layer["<key>"].terraform_data.policy'`.
- **Destroy:** removing a layer detaches it. It does **not** turn Security Hub CSPM off.
- **Drift:** content changes made outside Terraform are not detected until the move to
  `organizations-policy`. Attachments have drift detection.
- **Runner tools:** `bash`, the AWS CLI and `jq`.

## What does NOT belong here

- Regions, locked parameters and the mandatory controls: the project
  [`securityhub-cspm-baseline`](../securityhub-cspm-baseline/README.md).
- Enabling the policy type on the root: the project `org-policy-types`.
- The delegated administrator: managed centrally for all services.
- Unified Security Hub (V2, policy type `SECURITYHUB_POLICY`), forwarding findings, deny-list
  mode, Region-specific blocks and `@@remove` operators: not supported here.

## References

- [Security Hub CSPM policies in Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_manage_policies_security_hub_cspm.html)
- [Quotas for AWS Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_reference_limits.html)
- [Module `organizations-policy-cli`](../../shared/modules/organizations-policy-cli/README.md)
- [Module `organizations-policy`](../../shared/modules/organizations-policy/README.md)
- [org-policy-types](../org-policy-types/README.md)
- [org-trusted-access](../../../landing-zone/projects/org-trusted-access/README.md)
