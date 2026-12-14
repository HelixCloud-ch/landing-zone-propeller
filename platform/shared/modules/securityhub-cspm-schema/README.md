# securityhub-cspm-schema

The input schema of one Security Hub CSPM policy: it types, checks and normalizes the
standards, enabled controls and custom control parameters. It configures nothing. Used by
[`securityhub-cspm-baseline`](../../../projects/securityhub-cspm-baseline/README.md) and
[`securityhub-cspm-layers`](../../../projects/securityhub-cspm-layers/README.md), so both
projects, and both layer sources (variable and YAML files), share one type and one set of
checks.

## What this creates

Nothing. The module has no resources and no provider. It returns its inputs, checked and
normalized. The calling project renders the policy document (its own operators and locks).

## Parameters

`parameters` is a map of control ID to parameter name to one object:

| Field | Use for | Example |
|---|---|---|
| `value` | Boolean, Enum and Integer parameters | `{ value = 30 }`, `{ value = true }`, `{ value = "INFO" }` |
| `values` | EnumList, IntegerList and StringList parameters | `{ values = [443, 8443] }` |
| `locked` | Baseline only: `false` lets layers change the value. The baseline default is `true`. The layers project rejects it. | `{ value = 30, locked = false }` |

```hcl
parameters = {
  "ACM.1"  = { daysToExpiration = { value = 30 } }
  "EC2.18" = { authorizedTcpPorts = { values = [443, 8443] } }
}
```

```yaml
parameters:
  ACM.1:
    daysToExpiration: { value: 30 }
  EC2.18:
    authorizedTcpPorts: { values: [443, 8443] }
```

Numbers and booleans become strings (`"30"`, `"true"`). AWS converts each value to the type of
the parameter in its catalog. Only the shape matters: a scalar for `value`, a list for
`values`. This was verified in a test organization: Integer, Boolean, Enum, EnumList,
IntegerList and StringList parameters given as strings were applied with their types. The
parameter types and allowed values of each control are in the
[Security Hub CSPM controls reference](https://docs.aws.amazon.com/securityhub/latest/userguide/securityhub-controls-reference.html).

## Checks

At plan time:

- Standards look like `<name>/v/<version>`. Control IDs look like `<Service>.<number>`.
- Every `parameters` key is a control ID with at least one parameter.
- Every parameter sets exactly one of `value` and `values`. A misspelled field (for example
  `valeu`) is dropped by the type conversion, so this rule reports it too.

At apply time, `CreatePolicy` and `UpdatePolicy` check the parameter names, ranges and allowed
values. Their error message does not name the parameter: check the values against the controls
reference.

Inputs that are `null` (for example an empty YAML field) take the defaults (empty).

Outputs: `standards`, `enabled_controls`, `parameter_values` (control ID to name to a string or
a list of strings) and `parameter_locked` (control ID to name to `true`, `false` or `null`).

## What does NOT belong here

- The policy document and its operators (`@@assign`, `@@append`, locks): the calling project.
- Rules about the role of a policy (a baseline needs standards and controls, a layer never
  locks): the calling project.
- Targets and pipeline inputs: the calling project.

## References

- [Understanding control parameters in Security Hub CSPM](https://docs.aws.amazon.com/securityhub/latest/userguide/custom-control-parameters.html)
- [Security Hub CSPM policy syntax](https://docs.aws.amazon.com/organizations/latest/userguide/orgs_manage_policies_security_hub_cspm_syntax.html)
