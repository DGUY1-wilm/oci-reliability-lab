# Creates the 5 alarms and the email alerts.
locals {
  runbook_url = "https://github.com/DGUY1-wilm/oci-reliability-lab/blob/main/docs/runbook.md"
}

resource "oci_ons_notification_topic" "alerts" {
  compartment_id = var.compartment_ocid
  name           = "reliability-lab-alerts"
  description    = "Alarm notifications for the OCI Reliability Lab"
}

# OCI emails a confirmation link. Alerts are NOT delivered until you click it.
resource "oci_ons_subscription" "email" {
  compartment_id = var.compartment_ocid
  topic_id       = oci_ons_notification_topic.alerts.id
  protocol       = "EMAIL"
  endpoint       = var.alert_email
}

locals {
  # repeat_notification_duration is intentionally unset everywhere: one email on
  # FIRING and one on OK. Keeps us far below the 1,000 free emails/month.
  alarms = {
    app_unhealthy = {
      severity  = "CRITICAL"
      namespace = "reliability_lab"
      query     = "app_health[1m].mean() < 1"
      pending   = "PT2M"
      anchor    = "appunhealthy"
      summary   = "The /health probe failed for 2 consecutive minutes."
    }
    heartbeat_missing = {
      severity  = "CRITICAL"
      namespace = "reliability_lab"
      query     = "app_health[1m].absent()"
      pending   = "PT5M"
      anchor    = "heartbeatmissing"
      summary   = "No health datapoints for 5 minutes (instance, reporter, or IAM is down)."
    }
    latency_high = {
      severity  = "WARNING"
      namespace = "reliability_lab"
      query     = "app_latency_ms[5m].percentile(0.95) > 300"
      pending   = "PT5M"
      anchor    = "latencyhigh"
      summary   = "p95 probe latency above 300 ms (latency SLO threshold)."
    }
    disk_high = {
      severity  = "WARNING"
      namespace = "reliability_lab"
      query     = "disk_used_pct[1m].max() > 90"
      pending   = "PT1M"
      anchor    = "diskhigh"
      summary   = "Root filesystem above 90% used."
    }
    cpu_high = {
      severity  = "WARNING"
      namespace = "oci_computeagent"
      query     = "CpuUtilization[1m]{resourceId = \"${oci_core_instance.app.id}\"}.mean() > 80"
      pending   = "PT5M"
      anchor    = "cpuhigh"
      summary   = "CPU above 80% for 5 minutes."
    }
  }
}

resource "oci_monitoring_alarm" "this" {
  for_each = local.alarms

  compartment_id        = var.compartment_ocid
  metric_compartment_id = var.compartment_ocid
  display_name          = "reliability-lab-${replace(each.key, "_", "-")}"
  namespace             = each.value.namespace
  query                 = each.value.query
  severity              = each.value.severity
  pending_duration      = each.value.pending
  destinations          = [oci_ons_notification_topic.alerts.id]
  is_enabled            = true
  message_format        = "ONS_OPTIMIZED"
  body                  = "${each.value.summary} Runbook: ${local.runbook_url}#${each.value.anchor}"
}
