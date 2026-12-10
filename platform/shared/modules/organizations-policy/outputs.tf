output "policy_id" {
  description = "Organizations policy ID."
  value       = aws_organizations_policy.this.id
}

output "name" {
  description = "Policy name."
  value       = aws_organizations_policy.this.name
}

output "type" {
  description = "Policy type."
  value       = aws_organizations_policy.this.type
}

output "target_ids" {
  description = "IDs the policy is attached to."
  value       = sort([for t in aws_organizations_policy_attachment.this : t.target_id])
}
