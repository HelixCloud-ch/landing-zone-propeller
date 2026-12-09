locals {
  account_ids = merge(
    { for n, id in var.workload_account_ids : lower(replace(n, " ", "-")) => id },
    { for n, id in var.landing_zone_account_ids : lower(replace(n, " ", "-")) => id },
  )

  root_id = one(data.aws_organizations_organization.this[*].roots[0].id)

  baseline_target_ids = var.baseline == null ? [] : distinct(concat(
    var.baseline.target_root ? [local.root_id] : [],
    [for path in var.baseline.target_ou_paths : var.ou_ids[path]],
    [for a in var.baseline.target_accounts : local.account_ids[a]],
    var.baseline.target_ids,
  ))

  policies = {
    for k, p in var.policies : k => {
      name        = "${var.name_prefix}-${k}"
      description = coalesce(p.description, "Security Hub CSPM layer ${k} managed by propeller.")
      target_ids = distinct(concat(
        [for path in p.target_ou_paths : var.ou_ids[path]],
        [for a in p.target_accounts : local.account_ids[a]],
        p.target_ids,
      ))
    }
  }

  tags = merge(var.consumer_tags, var.tags, var.propeller_tags)
}
