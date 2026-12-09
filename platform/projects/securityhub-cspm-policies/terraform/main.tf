data "aws_organizations_organization" "this" {
  count = var.baseline != null && try(var.baseline.target_root, false) ? 1 : 0
}

module "baseline" {
  source = "../../../shared/modules/securityhub-cspm-policy"
  count  = var.baseline == null ? 0 : 1

  name        = "${var.name_prefix}-baseline"
  description = "Security Hub CSPM baseline managed by propeller."
  role        = "baseline"
  target_ids  = local.baseline_target_ids

  regions          = var.baseline.regions
  standards        = var.baseline.standards
  enabled_controls = var.baseline.enabled_controls
  parameters = {
    for c, p in var.baseline.parameters : c => { values = jsondecode(p.values_json), locked = p.locked }
  }
  tags = local.tags
}

module "policy" {
  source   = "../../../shared/modules/securityhub-cspm-policy"
  for_each = local.layers

  name        = each.value.name
  description = each.value.description
  role        = "layer"
  target_ids  = each.value.target_ids

  standards        = each.value.standards
  enabled_controls = each.value.enabled_controls
  parameters       = each.value.parameters
  tags             = local.tags
}
