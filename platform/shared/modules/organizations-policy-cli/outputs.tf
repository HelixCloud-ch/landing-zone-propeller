output "policy_id" {
  description = "Organizations policy ID."
  value       = local.policy_id
}

output "name" {
  description = "Policy name."
  value       = terraform_data.policy.input.name
}

output "type" {
  description = "Policy type."
  value       = terraform_data.policy.input.type
}

output "target_ids" {
  description = "IDs the policy is attached to."
  value       = sort([for t in aws_organizations_policy_attachment.this : t.target_id])
}
