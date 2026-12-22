# Emails you if the project ever costs money.

# Cost guardrail. Everything in this lab is Always Free, so ANY actual spend
# in the compartment means something is misconfigured. Budgets are free.
# Note: budget data refreshes periodically (not real time), so this is a
# backstop, not a hard limit. OCI has no "stop at $X" switch.
resource "oci_budget_budget" "lab" {
  compartment_id = var.tenancy_ocid
  display_name   = "reliability-lab-budget"
  description    = "Should stay at $0. Alerts on any real spend."
  amount         = 1
  reset_period   = "MONTHLY"
  target_type    = "COMPARTMENT"
  targets        = [var.compartment_ocid]
}

resource "oci_budget_alert_rule" "any_spend" {
  budget_id      = oci_budget_budget.lab.id
  display_name   = "any-actual-spend"
  type           = "ACTUAL"
  threshold_type = "PERCENTAGE"
  threshold      = 1 # 1% of $1 = $0.01
  recipients     = var.alert_email
  message        = "OCI Reliability Lab compartment has real spend. Check Cost Analysis now."
}
