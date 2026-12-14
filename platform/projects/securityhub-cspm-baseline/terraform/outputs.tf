output "policy_name" {
  description = "Name of the baseline policy."
  value       = module.baseline.name
}

output "policy_id" {
  description = "ID of the baseline policy."
  value       = module.baseline.policy_id
}

output "policy_content" {
  description = "Rendered policy JSON, for review."
  value       = local.content
}
