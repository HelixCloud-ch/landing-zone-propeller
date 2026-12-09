locals {
  account_ids = merge(
    { for n, id in var.workload_account_ids : lower(replace(n, " ", "-")) => id },
    { for n, id in var.landing_zone_account_ids : lower(replace(n, " ", "-")) => id },
  )

  root_id = one(data.aws_organizations_organization.this[*].roots[0].id)

  layer_dir       = "${path.module}/${var.policies_path}"
  layer_file_keys = [for f in fileset(local.layer_dir, "*.yaml") : trimsuffix(f, ".yaml")]
  layer_file_known_keys = [
    "description", "target_ou_paths", "target_accounts", "target_ids",
    "standards", "enabled_controls", "parameters",
  ]

  layer_files_raw = { for k in local.layer_file_keys : k => yamldecode(file("${local.layer_dir}/${k}.yaml")) }

  # try() fills the defaults, so a typo in a key name would go unnoticed.
  # The precondition on output policy_names reports the unknown keys.
  file_unknown_keys = {
    for k, v in local.layer_files_raw : k => sort(tolist(setsubtract(try(keys(v), []), local.layer_file_known_keys)))
    if length(setsubtract(try(keys(v), []), local.layer_file_known_keys)) > 0
  }

  variable_layers = {
    for k, p in var.policies : k => {
      description      = p.description
      target_ou_paths  = p.target_ou_paths
      target_accounts  = p.target_accounts
      target_ids       = p.target_ids
      standards        = p.standards
      enabled_controls = p.enabled_controls
      parameters       = { for c, q in p.parameters : c => { values = jsondecode(q.values_json) } }
    }
  }

  file_layers = {
    for k, v in local.layer_files_raw : k => {
      description      = try(v.description, null)
      target_ou_paths  = try(v.target_ou_paths, [])
      target_accounts  = try(v.target_accounts, [])
      target_ids       = try(v.target_ids, [])
      standards        = try(v.standards, [])
      enabled_controls = try(v.enabled_controls, [])
      parameters       = { for c, q in try(v.parameters, {}) : c => { values = q } }
    }
  }

  layer_inputs = merge(local.variable_layers, local.file_layers)

  # An unknown name resolves to nothing. The precondition on output
  # policy_names reports it with its owner.
  layers = {
    for k, p in local.layer_inputs : k => {
      name        = "${var.name_prefix}-${k}"
      description = coalesce(p.description, "Security Hub CSPM layer ${k} managed by propeller.")
      target_ids = distinct(concat(
        [for path in p.target_ou_paths : try(var.ou_ids[path], "") if try(var.ou_ids[path], "") != ""],
        [for a in p.target_accounts : try(local.account_ids[a], "") if try(local.account_ids[a], "") != ""],
        p.target_ids,
      ))
      standards        = p.standards
      enabled_controls = p.enabled_controls
      parameters       = p.parameters
    }
  }

  baseline_ou_paths = var.baseline == null ? [] : var.baseline.target_ou_paths
  baseline_accounts = var.baseline == null ? [] : var.baseline.target_accounts

  baseline_target_ids = var.baseline == null ? [] : distinct(concat(
    var.baseline.target_root ? [local.root_id] : [],
    [for path in local.baseline_ou_paths : try(var.ou_ids[path], "") if try(var.ou_ids[path], "") != ""],
    [for a in local.baseline_accounts : try(local.account_ids[a], "") if try(local.account_ids[a], "") != ""],
    var.baseline.target_ids,
  ))

  unknown_targets = concat(
    [for path in local.baseline_ou_paths : "baseline: OU path ${path}" if !contains(keys(var.ou_ids), path)],
    [for a in local.baseline_accounts : "baseline: account ${a}" if !contains(keys(local.account_ids), a)],
    flatten([
      for k, p in local.layer_inputs : concat(
        [for path in p.target_ou_paths : "${k}: OU path ${path}" if !contains(keys(var.ou_ids), path)],
        [for a in p.target_accounts : "${k}: account ${a}" if !contains(keys(local.account_ids), a)],
      )
    ]),
  )

  bad_layer_keys = [
    for k in keys(local.layer_inputs) : k if !can(regex("^[a-z0-9-]{1,40}$", k)) || k == "baseline"
  ]

  duplicate_layer_keys = sort(tolist(setintersection(keys(local.variable_layers), keys(local.file_layers))))

  tags = merge(var.consumer_tags, var.tags, var.propeller_tags)
}
