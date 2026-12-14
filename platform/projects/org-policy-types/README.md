# org-policy-types

Runs in the **management account**. Enables
[AWS Organizations policy types](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_manage_policies.html)
on the organization root, before the projects that create and attach policies
of those types (for example
[`securityhub-cspm-baseline`](../securityhub-cspm-baseline/README.md)).

## What this creates

| Resource | When | Created by |
|---|---|---|
| Policy type on the organization root (`EnablePolicyType`) | One per `policy_types` item that is not `ENABLED` | this project (AWS CLI) |
| Disabled policy type (`DisablePolicyType`) | `reconcile = true`: one per enabled type that is not in `policy_types` or `protected_policy_types` | this project (AWS CLI) |

A `just` project calling the AWS CLI, with no Terraform state. A policy type
has no clean Terraform resource: it is only reachable by adopting
`aws_organizations_organization`, which is authoritative over every policy
type and trusted-access principal in an organization that Control Tower also
manages. Every step is idempotent and runs on each apply, so manual drift is
corrected on the next deploy.

## What `apply` does

1. Reads the status of every type on the root with `list-roots`.
   `enable-policy-type` fails on an already-enabled type.
2. Stops with an error, before any change, if a type it must change is in a
   pending state it cannot act on (for example a listed type in
   `PENDING_DISABLE`). Run the deploy again when that change is complete.
3. Calls `enable-policy-type` for each listed type that is disabled. A listed
   type in `PENDING_ENABLE` is only waited for.
4. With `reconcile = true` only: calls `disable-policy-type` for each enabled
   type that is not listed and not protected.
5. Waits until every change is complete, so the policy projects can attach
   policies right after. Bounded by `policy_type_timeout_seconds`.

`plan` prints the status of every type on the root and what `apply` will do,
and changes nothing. For a type that `apply` will disable, it also prints the
number of policies of that type.

`destroy` is a no-op: disabling a policy type detaches every policy of that
type from all entities in the root
([Disabling a policy type](https://docs.aws.amazon.com/organizations/latest/userguide/disable-policy-type.html)).

## Enable only or reconcile

With `reconcile = false` (default), the project only enables the listed
types. An enabled type that is not listed stays as it is. Use this mode when
other projects or steps also enable policy types, for example
`backup-org-settings` for `BACKUP_POLICY`, or several `org-policy-types`
steps that each enable the types of their own platform.

With `reconcile = true`, the list is the complete set of policy types in the
organization: the project also disables every enabled type that is not
listed. Disabling a type detaches every policy of that type. Use this mode
only when one step manages all policy types centrally:

- Only one `org-policy-types` step in the organization has `reconcile = true`.
- Every type that another project enables is in its list. Otherwise the two
  projects undo each other on every deploy, and the policies of that type are
  detached each time. For `BACKUP_POLICY`, list it here and set
  `enable_backup_policy_type = false` in `backup-org-settings`.
- Read the `plan` output before every apply: a `-` line shows a type that
  will be disabled and the number of its policies.

`protected_policy_types` are never disabled, even with `reconcile = true`.
The default protects `SERVICE_CONTROL_POLICY` and `RESOURCE_CONTROL_POLICY`:
Control Tower implements its controls with SCPs and, for some controls,
with [RCPs](https://docs.aws.amazon.com/controltower/latest/controlreference/rcp-controls.html).

## Inputs

Pipeline `literal` inputs:

| Input | Default | Meaning |
|-------|---------|---------|
| `policy_types` | none (required) | JSON list of policy type names as in the API, for example `["SECURITYHUB_CSPM_POLICY"]`. Not empty, no duplicates |
| `reconcile` | `false` | `true` also disables enabled types that are not listed (see above) |
| `protected_policy_types` | `["SERVICE_CONTROL_POLICY","RESOURCE_CONTROL_POLICY"]` | JSON list of types that are never disabled. May be empty |
| `policy_type_timeout_seconds` | `300` | Max wait for every change to complete |

The project checks only the format of the names (`^[A-Z][A-Z0-9_]*$`). The
API rejects an unknown type, so new AWS policy types work without a change
here.

Run this step before the steps that create policies:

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
```

## Outputs

`root_id`, `policy_type_status` (map of each listed type to its status) and
`enabled_policy_types` (every type enabled on the root after the apply,
listed or not), for example
`{"root_id": "r-examplerootid111", "policy_type_status": {"SECURITYHUB_CSPM_POLICY": "ENABLED"}, "enabled_policy_types": ["SECURITYHUB_CSPM_POLICY", "SERVICE_CONTROL_POLICY"]}`.

## Operational notes

- Trusted access is **not** handled here. Policy types of AWS services (for
  example `BACKUP_POLICY`, `SECURITYHUB_CSPM_POLICY`) need trusted access for
  the service first: add the service principal to the landing zone's
  [`org-trusted-access`](../../../landing-zone/projects/org-trusted-access/README.md)
  `trusted_service_principals` and deploy the landing zone first.
  `EnablePolicyType` fails with `SERVICE_ACCESS_NOT_ENABLED` otherwise
  ([EnablePolicyType errors](https://docs.aws.amazon.com/organizations/latest/APIReference/API_EnablePolicyType.html#API_EnablePolicyType_Errors)).
  The page of each policy type lists its prerequisites.
- `SERVICE_CONTROL_POLICY` is normally enabled by Control Tower. Listing it
  here is harmless: an enabled type is not changed.
- `backup-org-settings` also enables `BACKUP_POLICY`. With
  `reconcile = false`, both projects only enable, so listing the type in both
  does not conflict.
- To disable a type for good with `reconcile = true`, first remove its
  policies and their projects, then remove the type from the list.
- The runner needs the AWS CLI, `bash` and `jq` (all in the deploy-runner image).

## What does NOT belong here

- The policies and their attachments — the policy projects (for example
  `securityhub-cspm-baseline`, `securityhub-cspm-layers`, `backup-policies`).
- Delegated administrators — managed centrally for all services.
- Trusted access for AWS services — the landing zone's `org-trusted-access`.
- Settings of a service beyond the policy type (for example AWS Backup global
  settings) — the service project (`backup-org-settings`).

## References

- [Managing organization policies](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_manage_policies.html)
- [EnablePolicyType](https://docs.aws.amazon.com/organizations/latest/APIReference/API_EnablePolicyType.html)
- [DisablePolicyType](https://docs.aws.amazon.com/organizations/latest/APIReference/API_DisablePolicyType.html)
- [ListRoots](https://docs.aws.amazon.com/organizations/latest/APIReference/API_ListRoots.html)
- [Disabling a policy type](https://docs.aws.amazon.com/organizations/latest/userguide/disable-policy-type.html)
