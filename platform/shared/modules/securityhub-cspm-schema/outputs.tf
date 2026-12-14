output "standards" {
  description = "Standard IDs, as given."
  value       = var.standards
}

output "enabled_controls" {
  description = "Control IDs, as given."
  value       = var.enabled_controls
}

output "parameter_values" {
  description = "Control ID to parameter name to its value: a string, or a list of strings."
  value = {
    for c, ps in var.parameters : c => {
      for n, p in ps : n => [for x in [p.value, p.values] : x if x != null][0]
    }
  }
}

output "parameter_locked" {
  description = "Control ID to parameter name to locked (true, false or null when not set)."
  value       = { for c, ps in var.parameters : c => { for n, p in ps : n => p.locked } }
}
