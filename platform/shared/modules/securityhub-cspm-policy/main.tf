locals {
  is_baseline = var.role == "baseline"
  list_op     = local.is_baseline ? "@@assign" : "@@append"

  # Operators that stop child policies from changing a key. Layers set none.
  lock_none   = { for k, v in { "@@operators_allowed_for_child_policies" = ["@@none"] } : k => v if local.is_baseline }
  lock_append = { for k, v in { "@@operators_allowed_for_child_policies" = ["@@append"] } : k => v if local.is_baseline }

  parameters = { for c, p in var.parameters : c => { values = p.values, locked = try(p.locked, true) } }

  parameter_blocks = {
    for c, p in local.parameters : c => {
      for n, v in p.values : n => merge(
        { "@@assign" = v },
        { for k, o in { "@@operators_allowed_for_child_policies" = p.locked ? ["@@none"] : ["@@assign"] } : k => o if local.is_baseline }
      )
    }
  }

  document = {
    securityhub_cspm = {
      cspm_enablement = {
        enable_in_regions  = merge({ (local.list_op) = var.regions }, local.lock_none)
        disable_in_regions = merge({ (local.list_op) = [] }, local.lock_none)
      }
      cspm_standards_controls = {
        default = merge(
          {
            controls_configuration = merge(
              { default_control_association_status = merge({ "@@assign" = "DISABLED" }, local.lock_none) },
              { for k, v in { enabled_controls = merge({ (local.list_op) = var.enabled_controls }, local.lock_append) } : k => v if length(var.enabled_controls) > 0 },
            )
          },
          { for k, v in { enabled_standards = merge({ (local.list_op) = var.standards }, local.lock_append) } : k => v if length(var.standards) > 0 },
          { for k, v in { custom_control_parameters = local.parameter_blocks } : k => v if length(local.parameter_blocks) > 0 },
        )
      }
    }
  }

  content = jsonencode(local.document)

  # Shared by every provisioner. Destroy-time provisioners may only read self,
  # so the text also travels in the resource input.
  org_lib = <<-EOT
    policy_id() {
      aws organizations list-policies --filter SECURITYHUB_CSPM_POLICY --output json |
        jq -r --arg n "$NAME" '.Policies[] | select(.Name == $n) | .Id'
    }

    org_call() {
      local benign="$1"
      shift
      local out i
      for i in $(seq 1 10); do
        if out="$("$@" 2>&1)"; then
          return 0
        fi
        if [[ -n "$benign" && "$out" == *"$benign"* ]]; then
          echo "skipped: $benign"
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
  EOT
}

# Stand-in for aws_organizations_policy: the provider rejects the policy type
# SECURITYHUB_CSPM_POLICY until it ships a newer Organizations SDK.
resource "terraform_data" "policy" {
  input            = { name = var.name, lib = local.org_lib }
  triggers_replace = [var.name]

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    environment = {
      NAME        = var.name
      DESCRIPTION = var.description
      CONTENT     = local.content
      TAGS        = jsonencode(var.tags)
      ORG_LIB     = local.org_lib
    }
    command = <<-EOT
      set -euo pipefail
      eval "$ORG_LIB"
      id="$(policy_id)"
      if [[ -z "$id" ]]; then
        args=(--type SECURITYHUB_CSPM_POLICY --name "$NAME" --description "$DESCRIPTION" --content "$CONTENT")
        if [[ "$TAGS" != "{}" ]]; then
          args+=(--tags "$(jq -c 'to_entries | map({Key: .key, Value: .value})' <<<"$TAGS")")
        fi
        org_call "" aws organizations create-policy "$${args[@]}" >/dev/null
        echo "created $NAME"
      fi
    EOT
  }

  provisioner "local-exec" {
    when        = destroy
    interpreter = ["bash", "-c"]
    environment = {
      NAME    = self.input.name
      ORG_LIB = self.input.lib
    }
    command = <<-EOT
      set -euo pipefail
      eval "$ORG_LIB"
      id="$(policy_id)"
      if [[ -z "$id" ]]; then
        echo "$NAME not found"
        exit 0
      fi
      org_call PolicyNotFoundException aws organizations delete-policy --policy-id "$id"
      echo "deleted $NAME"
    EOT
  }
}

# Stand-in for the content update of aws_organizations_policy: runs in place
# on the existing policy, so attachments stay in place.
resource "terraform_data" "policy_content" {
  input            = { name = var.name, description = var.description, content = local.content }
  triggers_replace = [local.content, var.description, var.tags]

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    environment = {
      NAME        = var.name
      DESCRIPTION = var.description
      CONTENT     = local.content
      TAGS        = jsonencode(var.tags)
      ORG_LIB     = local.org_lib
    }
    command = <<-EOT
      set -euo pipefail
      eval "$ORG_LIB"
      id="$(policy_id)"
      if [[ -z "$id" ]]; then
        echo "policy $NAME not found" >&2
        exit 1
      fi
      stale="$(aws organizations list-tags-for-resource --resource-id "$id" --output json |
        jq -c --argjson want "$TAGS" '[.Tags[].Key | select(. as $k | $want | has($k) | not)]')"
      if [[ "$stale" != "[]" ]]; then
        org_call "" aws organizations untag-resource --resource-id "$id" --tag-keys $(jq -r 'join(" ")' <<<"$stale")
      fi
      if [[ "$TAGS" != "{}" ]]; then
        org_call "" aws organizations tag-resource --resource-id "$id" \
          --tags "$(jq -c 'to_entries | map({Key: .key, Value: .value})' <<<"$TAGS")"
      fi
      same="$(aws organizations describe-policy --policy-id "$id" --output json |
        jq -r --arg c "$CONTENT" --arg d "$DESCRIPTION" \
          '((.Policy.Content | fromjson) == ($c | fromjson)) and (.Policy.PolicySummary.Description == $d)')"
      if [[ "$same" == "true" ]]; then
        echo "$NAME is up to date"
        exit 0
      fi
      org_call "" aws organizations update-policy --policy-id "$id" --content "$CONTENT" --description "$DESCRIPTION" >/dev/null
      echo "updated $NAME"
    EOT
  }

  depends_on = [terraform_data.policy]
}

# Stand-in for aws_organizations_policy_attachment.
resource "terraform_data" "attachment" {
  for_each = toset(var.target_ids)

  input            = { name = var.name, target = each.value, lib = local.org_lib }
  triggers_replace = [var.name, each.value]

  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    environment = {
      NAME    = var.name
      TARGET  = each.value
      ORG_LIB = local.org_lib
    }
    command = <<-EOT
      set -euo pipefail
      eval "$ORG_LIB"
      id="$(policy_id)"
      if [[ -z "$id" ]]; then
        echo "policy $NAME not found" >&2
        exit 1
      fi
      org_call DuplicatePolicyAttachmentException aws organizations attach-policy --policy-id "$id" --target-id "$TARGET"
      echo "attached $NAME to $TARGET"
    EOT
  }

  provisioner "local-exec" {
    when        = destroy
    interpreter = ["bash", "-c"]
    environment = {
      NAME    = self.input.name
      TARGET  = self.input.target
      ORG_LIB = self.input.lib
    }
    command = <<-EOT
      set -euo pipefail
      eval "$ORG_LIB"
      id="$(policy_id)"
      if [[ -z "$id" ]]; then
        echo "$NAME not found"
        exit 0
      fi
      org_call PolicyNotAttachedException aws organizations detach-policy --policy-id "$id" --target-id "$TARGET"
      echo "detached $NAME from $TARGET"
    EOT
  }

  depends_on = [terraform_data.policy_content]
}
