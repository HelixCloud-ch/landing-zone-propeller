module "schema" {
  source = "../../../shared/modules/securityhub-cspm-schema"

  standards        = var.standards
  enabled_controls = var.enabled_controls
  parameters       = var.parameters
}

module "baseline" {
  source = "../../../shared/modules/organizations-policy-cli"

  name               = local.policy_name
  description        = var.description
  type               = "SECURITYHUB_CSPM_POLICY"
  content            = local.content
  max_content_length = 10000
  target_ids         = local.target_ids
  tags               = local.tags
}
