# Types and checks the Security Hub settings of every layer, from the variable
# and from the files. A wrong type in a file fails here, named by its key.
module "schema" {
  source   = "../../../shared/modules/securityhub-cspm-schema"
  for_each = local.raw

  standards        = try(each.value.standards, null)
  enabled_controls = try(each.value.enabled_controls, null)
  parameters       = try(each.value.parameters, null)
}

# A failed check leaves the module without instances, so the plan reports the
# check (output policy_names) and not the module input errors that follow it.
module "layer" {
  source   = "../../../shared/modules/organizations-policy-cli"
  for_each = { for k, l in local.layers : k => l if local.checks_ok }

  name               = local.layer_names[each.key]
  description        = coalesce(each.value.description, "Security Hub CSPM layer ${each.key} managed by propeller.")
  type               = "SECURITYHUB_CSPM_POLICY"
  content            = local.contents[each.key]
  max_content_length = 10000
  target_ids         = local.layer_target_ids[each.key]
  tags               = local.tags
}
