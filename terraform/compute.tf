data "oci_identity_availability_domains" "ads" {
  compartment_id = var.tenancy_ocid
}

# Latest Oracle Linux 9 platform image that is compatible with the chosen shape
# (aarch64 for A1, x86_64 for E2.1.Micro). Excludes GPU/Minimal variants.
data "oci_core_images" "ol9" {
  compartment_id           = var.compartment_ocid
  operating_system         = "Oracle Linux"
  operating_system_version = "9"
  shape                    = var.instance_shape
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"

  filter {
    name   = "display_name"
    values = ["^Oracle-Linux-9\\.[0-9]+-(aarch64-)?20[0-9]{2}\\."]
    regex  = true
  }
}

locals {
  is_flex = var.instance_shape == "VM.Standard.A1.Flex"
  ad_name = data.oci_identity_availability_domains.ads.availability_domains[var.ad_index].name

  cloud_init = templatefile("${path.module}/cloud-init.yaml.tftpl", {
    app_py         = filebase64("${path.module}/../app/app.py")
    reporter_py    = filebase64("${path.module}/../app/health_reporter.py")
    gunicorn_conf  = filebase64("${path.module}/../app/gunicorn.conf.py")
    requirements   = filebase64("${path.module}/../app/requirements.txt")
    app_unit       = filebase64("${path.module}/../app/systemd/reliability-app.service")
    reporter_unit  = filebase64("${path.module}/../app/systemd/health-reporter.service")
    reporter_timer = filebase64("${path.module}/../app/systemd/health-reporter.timer")
    app_port       = local.app_port
  })
}

resource "oci_core_instance" "app" {
  compartment_id      = var.compartment_ocid
  availability_domain = local.ad_name
  display_name        = "reliability-lab-app-1"
  shape               = var.instance_shape

  dynamic "shape_config" {
    for_each = local.is_flex ? [1] : []
    content {
      ocpus         = var.a1_ocpus
      memory_in_gbs = var.a1_memory_gbs
    }
  }

  source_details {
    source_type             = "image"
    source_id               = data.oci_core_images.ol9.images[0].id
    boot_volume_size_in_gbs = var.boot_volume_gbs
  }

  create_vnic_details {
    subnet_id        = oci_core_subnet.public.id
    assign_public_ip = true
    hostname_label   = "app1"
  }

  # Only IMDSv2 (/opc/v2 + "Authorization: Bearer Oracle" header).
  instance_options {
    are_legacy_imds_endpoints_disabled = true
  }

  # Oracle Cloud Agent publishes CpuUtilization etc. to oci_computeagent.
  agent_config {
    is_monitoring_disabled = false
    is_management_disabled = false
  }

  metadata = {
    ssh_authorized_keys = trimspace(file(pathexpand(var.ssh_public_key_path)))
    user_data           = base64encode(local.cloud_init)
  }

  # Delete the boot volume on destroy. Orphaned boot volumes count against
  # the 200 GB Always Free block storage limit.
  preserve_boot_volume = false

  lifecycle {
    # A newer OL9 image should not force a rebuild on every plan.
    ignore_changes = [source_details[0].source_id]
  }
}
