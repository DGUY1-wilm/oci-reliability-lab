# Builds the private network and its firewall rules.
locals {
  app_port = 8080
  vcn_cidr = "10.0.0.0/16"
}

resource "oci_core_vcn" "lab" {
  compartment_id = var.compartment_ocid
  cidr_blocks    = [local.vcn_cidr]
  display_name   = "reliability-lab-vcn"
  dns_label      = "rellab"
}

resource "oci_core_internet_gateway" "lab" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.lab.id
  display_name   = "reliability-lab-igw"
  enabled        = true
}

resource "oci_core_route_table" "public" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.lab.id
  display_name   = "reliability-lab-public-rt"

  route_rules {
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
    network_entity_id = oci_core_internet_gateway.lab.id
  }
}

resource "oci_core_security_list" "public" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.lab.id
  display_name   = "reliability-lab-public-sl"

  egress_security_rules {
    description = "All outbound (dnf, pip, OCI APIs)"
    destination = "0.0.0.0/0"
    protocol    = "all"
  }

  ingress_security_rules {
    description = "SSH from admin IP only"
    protocol    = "6" # TCP
    source      = var.admin_cidr
    tcp_options {
      min = 22
      max = 22
    }
  }

  # Failure experiment #3 flips this off with -var app_port_open=false
  dynamic "ingress_security_rules" {
    for_each = var.app_port_open ? [1] : []
    content {
      description = "App HTTP from anywhere"
      protocol    = "6"
      source      = "0.0.0.0/0"
      tcp_options {
        min = local.app_port
        max = local.app_port
      }
    }
  }

  ingress_security_rules {
    description = "ICMP fragmentation-needed (path MTU discovery)"
    protocol    = "1"
    source      = "0.0.0.0/0"
    icmp_options {
      type = 3
      code = 4
    }
  }

  ingress_security_rules {
    description = "ICMP destination-unreachable from inside the VCN"
    protocol    = "1"
    source      = local.vcn_cidr
    icmp_options {
      type = 3
    }
  }
}

resource "oci_core_subnet" "public" {
  compartment_id             = var.compartment_ocid
  vcn_id                     = oci_core_vcn.lab.id
  cidr_block                 = "10.0.1.0/24"
  display_name               = "reliability-lab-public-subnet"
  dns_label                  = "public"
  route_table_id             = oci_core_route_table.public.id
  security_list_ids          = [oci_core_security_list.public.id]
  prohibit_public_ip_on_vnic = false
}
