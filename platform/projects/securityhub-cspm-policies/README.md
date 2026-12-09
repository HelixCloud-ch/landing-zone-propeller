# securityhub-cspm-policies

Organizations policies of type `SECURITYHUB_CSPM_POLICY`, created and attached from the
**management account**. They enable Security Hub CSPM, its standards, an allow-list of controls
and control parameters in every governed account and Region, and keep them in that state. There
is no home Region, so this works in opt-in Regions such as `eu-central-2`.

## What this creates

| Resource | When | Created by |
|---|---|---|
| `terraform_data` | Policy type on the root: once, only with `baseline` | this project |
| `terraform_data` | Policy, content and one per target: per baseline and per `policies` item | module `securityhub-cspm-policy` |
| `aws_securityhub_organization_admin_account` | One per baseline Region, only with `baseline.delegated_admin_account_id` | this project |

The policy resources are `terraform_data` with inline AWS CLI calls, because the `aws` provider
does not accept the policy type yet. The module README explains this and the swap to the
provider resources.

## Baseline and layers

- **Baseline** (one per organization, normally on the root): the mandatory controls for every
  account under its target. It locks the Regions and the allow-list mode. Standards and
  controls can only grow in children. A parameter is locked unless `locked = false`.
- **Layers** (`policies`, any number): add standards, controls and parameter values on OUs or
  accounts. A layer **adds, never removes**. If the baseline or a parent layer sets a value, a
  child cannot take it away.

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

Parameter values are JSON strings (`values_json`), so numbers, booleans and strings keep their
type. Parameter names are not case-sensitive: the effective policy shows them in lower case.

## Pipeline wiring

Use this project as several steps with separate state: one step with `baseline`, and one step
per group of layers (for example one per OU). Only the baseline step enables the policy type.

```yaml
- project: securityhub-baseline
  source: propeller:securityhub-cspm-policies
  target: management
  inputs:
    - name: "@landing-zone/workload-parameters.ou_ids"
      var: ou_ids
- project: securityhub-workloads-prod
  source: propeller:securityhub-cspm-policies
  target: management
  depends_on: [securityhub-baseline]
  inputs:
    - name: "@landing-zone/workload-parameters.ou_ids"
      var: ou_ids
```

Wire `@landing-zone/workload-parameters.account_ids` to `workload_account_ids` and
`@landing-zone/accounts.account_ids` to `landing_zone_account_ids` when a layer or the
baseline uses `target_accounts`. The control lists live in the step overlays. See
`terraform/config-baseline.auto.tfvars.example` and `terraform/config-layers.auto.tfvars.example`.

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

Policy names are `<name_prefix>-baseline` and `<name_prefix>-<policies key>`. For a layer, the
map key is part of the policy name and of the state address. Changing a key replaces the
policy.

**Policy names must be unique in the organization, across all steps.** The name is the
identity of a policy. If a policy with the same name already exists, the apply adopts it
without an error and overwrites its content. Give each step distinct `policies` keys or a
distinct `name_prefix`.

## Fields

`baseline` (null creates no baseline):

- `target_root`: attach to the root (default `true`). Then leave the other target lists empty.
- `target_ou_paths`, `target_accounts`, `target_ids`: other targets. Paths and names resolve
  through the pipeline inputs. IDs are a root, OU or 12-digit account ID.
- `regions`: Regions where the policy applies. Required.
- `standards`: standard IDs, for example `cis-aws-foundations-benchmark/v/5.0.0`. Required.
- `enabled_controls`: allow-list of control IDs, for example `ACM.1`. Required.
- `parameters`: per control ID, `values_json` (a JSON object as a string) and `locked`
  (default `true`).
- `delegated_admin_account_id`: optional delegated administrator account.

`policies` (layers, keyed by name):

- `target_ou_paths`, `target_accounts`, `target_ids`: at least one is required.
- `standards`, `enabled_controls`, `parameters`: at least one is required. `parameters` has
  only `values_json` per control.
- `description`: optional text of the policy.

Outputs: `baseline_policy_name`, `policy_names`, `policy_contents` (rendered JSON, for review),
`delegated_admin_account_id`. Policy IDs come with the swap to the provider resources.

## Operational notes

- **Prerequisites:** trusted access for `securityhub.amazonaws.com` (the landing-zone project
  `org-trusted-access`) and AWS Config recording through Control Tower.
- **Asynchronous apply:** the apply returns when Organizations accepts the policy. Standards
  need about 10 minutes to become `READY` in each account.
- **Management account:** it is covered only if `AWSServiceRoleForSecurityHub` exists there.
- **Delegated administrator:** optional, off by default. The policy works without it. A policy
  that disables Security Hub CSPM in a Region also removes the Regional administrator there;
  on the next refresh Terraform drops `aws_securityhub_organization_admin_account` from state,
  but the AWS Organizations registration stays. Remove it once, from the management account:
  `aws organizations deregister-delegated-administrator --account-id <id>
  --service-principal securityhub.amazonaws.com`.
- **Destroy:** removing a policy detaches it. It does **not** turn Security Hub CSPM off, and
  the policy type stays enabled. To turn it off, put the Region in `disable_in_regions`
  (not exposed in v1, set it by hand with the CLI), wait until the accounts are "not
  subscribed", then destroy. The off step is an `aws organizations update-policy`
  on the baseline policy. The next apply does not revert this change until the
  rendered content changes.
- **Drift:** changes made outside Terraform are not detected until the swap to the provider
  resources.
- **Runner tools:** `bash`, the AWS CLI and `jq` (as for `backup-org-settings`).

## What does NOT belong here

- Unified Security Hub (V2, policy type `SECURITYHUB_POLICY`): a separate service. It does not
  change this configuration and does not enable CSPM by itself.
- Forwarding findings (EventBridge): a later, separate project.
- Deny-list mode, Region-specific blocks and `@@remove` operators: not supported in v1.

## References

- [Security Hub CSPM policies in Organizations](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_manage_policies_securityhub.html)
- [Module README](../../shared/modules/securityhub-cspm-policy/README.md)
- [org-trusted-access](../../../landing-zone/projects/org-trusted-access/README.md)
