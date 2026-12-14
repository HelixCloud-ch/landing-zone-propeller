locals {
  account_ids = merge(
    { for n, id in var.workload_account_ids : lower(replace(n, " ", "-")) => id },
    { for n, id in var.landing_zone_account_ids : lower(replace(n, " ", "-")) => id },
  )

  # An unknown name resolves to nothing. The variable validations report it.
  target_ids = distinct(concat(
    [for path in var.target_ou_paths : var.ou_ids[path] if contains(keys(var.ou_ids), path)],
    [for a in var.target_accounts : local.account_ids[a] if contains(keys(local.account_ids), a)],
    var.target_ids,
  ))

  policy_name = join("-", compact([var.name_prefix, "baseline", var.name_suffix]))

  # locked defaults to true: layers cannot change the parameter.
  parameter_blocks = {
    for c, ps in module.schema.parameter_values : c => {
      for n, v in ps : n => {
        "@@assign"                               = v
        "@@operators_allowed_for_child_policies" = coalesce(module.schema.parameter_locked[c][n], true) ? ["@@none"] : ["@@assign"]
      }
    }
  }

  document = {
    securityhub_cspm = {
      cspm_enablement = {
        enable_in_regions = {
          "@@assign"                               = var.regions
          "@@operators_allowed_for_child_policies" = ["@@none"]
        }
        disable_in_regions = {
          "@@assign"                               = []
          "@@operators_allowed_for_child_policies" = ["@@none"]
        }
      }
      cspm_standards_controls = {
        default = merge(
          {
            controls_configuration = {
              default_control_association_status = {
                "@@assign"                               = "DISABLED"
                "@@operators_allowed_for_child_policies" = ["@@none"]
              }
              enabled_controls = {
                "@@assign"                               = module.schema.enabled_controls
                "@@operators_allowed_for_child_policies" = ["@@append"]
              }
            }
            enabled_standards = {
              "@@assign"                               = module.schema.standards
              "@@operators_allowed_for_child_policies" = ["@@append"]
            }
          },
          { for k, v in { custom_control_parameters = local.parameter_blocks } : k => v if length(local.parameter_blocks) > 0 },
        )
      }
    }
  }

  content = jsonencode(local.document)

  tags = merge(var.consumer_tags, var.tags, var.propeller_tags)
}
