# Lets the server send metrics without storing any keys.

# The instance publishes custom metrics (app_health, app_latency_ms,
# disk_used_pct) using an INSTANCE PRINCIPAL, so no API key ever lives on the VM.
#
# If your tenancy uses Identity Domains and this resource errors, create the
# dynamic group by hand (Identity & Security > Domains > Default > Dynamic
# groups) with the same name and matching rule, then delete this resource.
resource "oci_identity_dynamic_group" "lab_instances" {
  compartment_id = var.tenancy_ocid
  name           = "reliability-lab-instances"
  description    = "Compute instances in the reliability-lab compartment"
  matching_rule  = "ALL {instance.compartment.id = '${var.compartment_ocid}'}"
}

# Least privilege: the VM may only write metrics, only in this compartment,
# only to the reliability_lab namespace.
resource "oci_identity_policy" "lab_metrics" {
  compartment_id = var.tenancy_ocid
  name           = "reliability-lab-publish-metrics"
  description    = "Let lab instances post custom metrics to one namespace"
  statements = [
    "Allow dynamic-group ${oci_identity_dynamic_group.lab_instances.name} to use metrics in compartment id ${var.compartment_ocid} where target.metrics.namespace = 'reliability_lab'",
  ]
}
