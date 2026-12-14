locals {
  account_ids = merge(
    { for n, id in var.workload_account_ids : lower(replace(n, " ", "-")) => id },
    { for n, id in var.landing_zone_account_ids : lower(replace(n, " ", "-")) => id },
  )

  layer_dir = "${path.module}/${var.policies_path}"
  file_keys = [for f in fileset(local.layer_dir, "*.yaml") : trimsuffix(f, ".yaml")]
  files_raw = { for k in local.file_keys : k => yamldecode(file("${local.layer_dir}/${k}.yaml")) }

  known_fields  = ["description", "target_ou_paths", "target_accounts", "target_ids", "standards", "enabled_controls", "parameters"]
  target_fields = ["target_ou_paths", "target_accounts", "target_ids"]

  # Both sources. The module "schema" types and checks standards, controls and
  # parameters of every entry. Targets and description are typed here.
  raw = merge(var.policies, local.files_raw)

  layers = {
    for k, v in local.raw : k => {
      description     = try(tostring(v.description), null)
      target_ou_paths = try([for x in v.target_ou_paths : tostring(x)], [])
      target_accounts = try([for x in v.target_accounts : tostring(x)], [])
      target_ids      = try([for x in v.target_ids : tostring(x)], [])
    }
  }

  layer_names = { for k in keys(local.layers) : k => join("-", compact([var.name_prefix, k, var.name_suffix])) }

  # An unknown name resolves to nothing. The checks report it with its layer.
  layer_target_ids = {
    for k, l in local.layers : k => distinct(concat(
      [for p in l.target_ou_paths : var.ou_ids[p] if contains(keys(var.ou_ids), p)],
      [for a in l.target_accounts : local.account_ids[a] if contains(keys(local.account_ids), a)],
      l.target_ids,
    ))
  }

  # ── Checks (reported by the preconditions of output policy_names) ──────────

  bad_keys = [for k in keys(local.layers) : k if !can(regex("^[a-z0-9-]+$", k)) || k == "baseline"]

  duplicate_keys = sort(tolist(setintersection(toset(keys(var.policies)), toset(local.file_keys))))

  # A typed module input drops unknown attributes without an error, so a typo in
  # a top-level field of a file (for example enabled_control) is reported here.
  unknown_fields = {
    for k, v in local.files_raw : k => sort(tolist(setsubtract(try(keys(v), []), local.known_fields)))
    if length(setsubtract(try(keys(v), []), local.known_fields)) > 0
  }

  bad_types = flatten([
    for k, v in local.files_raw : concat(
      [for f in local.target_fields : "${k}: ${f} (list)" if try(v[f], null) != null && !can(tolist(v[f]))],
      try(v.description, null) != null && !can(tostring(v.description)) ? ["${k}: description (string)"] : [],
    )
  ])

  unknown_targets = flatten([
    for k, l in local.layers : concat(
      [for p in l.target_ou_paths : "${k}: OU path ${p}" if !contains(keys(var.ou_ids), p)],
      [for a in l.target_accounts : "${k}: account ${a}" if !contains(keys(local.account_ids), a)],
    )
  ])

  layers_without_content = [
    for k in keys(local.layers) : k
    if length(module.schema[k].standards) + length(module.schema[k].enabled_controls) + length(module.schema[k].parameter_values) == 0
  ]

  layers_without_target = [
    for k, l in local.layers : k if length(l.target_ou_paths) + length(l.target_accounts) + length(l.target_ids) == 0
  ]

  # Only a baseline locks parameters.
  locked_in_layers = flatten([
    for k in keys(local.layers) : [
      for c, ps in module.schema[k].parameter_locked : [for n, l in ps : "${k}: ${c}.${n}" if l != null]
    ]
  ])

  # Names of variable keys are checked by the name_suffix validation.
  long_file_names = [
    for k, n in local.layer_names : "${n} (${length(n)} characters)" if length(n) > 128 && contains(local.file_keys, k)
  ]

  checks_ok = (
    length(local.layers) > 0 &&
    alltrue([
      for e in [
        local.bad_keys, local.duplicate_keys, keys(local.unknown_fields), local.bad_types,
        local.unknown_targets, local.layers_without_content, local.layers_without_target,
        local.locked_in_layers, local.long_file_names,
      ] : length(e) == 0
    ])
  )

  # ── Documents ──────────────────────────────────────────────────────────────

  documents = {
    for k in keys(local.layers) : k => {
      securityhub_cspm = {
        cspm_enablement = {
          enable_in_regions  = { "@@append" = [] }
          disable_in_regions = { "@@append" = [] }
        }
        cspm_standards_controls = {
          default = merge(
            {
              controls_configuration = merge(
                { default_control_association_status = { "@@assign" = "DISABLED" } },
                { for a, b in { enabled_controls = { "@@append" = module.schema[k].enabled_controls } } : a => b if length(module.schema[k].enabled_controls) > 0 },
              )
            },
            { for a, b in { enabled_standards = { "@@append" = module.schema[k].standards } } : a => b if length(module.schema[k].standards) > 0 },
            {
              for a, b in {
                custom_control_parameters = {
                  for c, ps in module.schema[k].parameter_values : c => { for n, v in ps : n => { "@@assign" = v } }
                }
              } : a => b if length(module.schema[k].parameter_values) > 0
            },
          )
        }
      }
    }
  }

  contents = { for k, d in local.documents : k => jsonencode(d) }

  tags = merge(var.consumer_tags, var.tags, var.propeller_tags)
}
