output "baseline_policy_name" {
  description = "Name of the baseline policy. Null without a baseline."
  value       = one(module.baseline[*].name)
}

output "policy_names" {
  description = "Map of policies key to the layer policy name."
  value       = { for k, m in module.policy : k => m.name }
}

output "policy_contents" {
  description = "Map of policies key (and 'baseline') to the rendered policy JSON."
  value = merge(
    { for m in module.baseline : "baseline" => m.content },
    { for k, m in module.policy : k => m.content },
  )
}

output "delegated_admin_account_id" {
  description = "Delegated administrator account ID. Null when not set."
  value       = try(values(aws_securityhub_organization_admin_account.this)[0].admin_account_id, null)
}
