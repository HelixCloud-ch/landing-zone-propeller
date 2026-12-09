data "aws_organizations_organization" "this" {
  count = var.baseline == null ? 0 : 1
}

# The policy type has no standalone resource (only the authoritative
# aws_organizations_organization). Disabling it detaches every policy, so
# destroy leaves it enabled.
resource "terraform_data" "policy_type" {
  count = var.baseline == null ? 0 : 1

  input = local.root_id

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    environment = { ROOT_ID = self.input }
    command     = <<-EOT
      set -euo pipefail
      type=SECURITYHUB_CSPM_POLICY
      retry() {
        local out i
        for i in $(seq 1 10); do
          if out="$("$@" 2>&1)"; then
            printf '%s\n' "$out"
            return 0
          fi
          if [[ "$out" == *ConcurrentModificationException* || "$out" == *TooManyRequestsException* ]]; then
            sleep 5
            continue
          fi
          echo "$out" >&2
          return 1
        done
        echo "giving up after retries: $out" >&2
        return 1
      }
      status() {
        retry aws organizations list-roots --output json |
          jq -r --arg id "$ROOT_ID" --arg t "$type" \
            '.Roots[] | select(.Id == $id) | .PolicyTypes[] | select(.Type == $t) | .Status'
      }
      current="$(status)"
      if [[ "$current" == "ENABLED" ]]; then
        echo "$type already enabled"
        exit 0
      fi
      if [[ -z "$current" ]]; then
        retry aws organizations enable-policy-type --root-id "$ROOT_ID" --policy-type "$type" >/dev/null
      fi
      for _ in $(seq 1 30); do
        if [[ "$(status)" == "ENABLED" ]]; then
          echo "$type enabled"
          exit 0
        fi
        sleep 10
      done
      echo "timeout waiting for $type to be enabled" >&2
      exit 1
    EOT
  }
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

  depends_on = [terraform_data.policy_type]
}

module "policy" {
  source   = "../../../shared/modules/securityhub-cspm-policy"
  for_each = local.policies

  name        = each.value.name
  description = each.value.description
  role        = "layer"
  target_ids  = each.value.target_ids

  standards        = var.policies[each.key].standards
  enabled_controls = var.policies[each.key].enabled_controls
  parameters = {
    for c, p in var.policies[each.key].parameters : c => { values = jsondecode(p.values_json) }
  }
  tags = local.tags

  depends_on = [terraform_data.policy_type]
}

resource "aws_securityhub_organization_admin_account" "this" {
  for_each = var.baseline != null && try(var.baseline.delegated_admin_account_id, null) != null ? toset(var.baseline.regions) : toset([])

  region           = each.value
  admin_account_id = var.baseline.delegated_admin_account_id

  depends_on = [module.baseline]
}
