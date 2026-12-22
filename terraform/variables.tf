# Lists the settings you can change, with safe limits.
variable "tenancy_ocid" {
  description = "Tenancy OCID (root compartment). Used for availability domains, IAM, and the budget."
  type        = string
}

variable "compartment_ocid" {
  description = "OCID of the 'reliability-lab' compartment that holds every lab resource."
  type        = string
}

variable "region" {
  description = "Your HOME region (Always Free resources only exist there), e.g. us-chicago-1."
  type        = string
}

variable "oci_profile" {
  description = "Profile name in ~/.oci/config."
  type        = string
  default     = "DEFAULT"
}

variable "ssh_public_key_path" {
  description = "Path to the SSH PUBLIC key for the opc user."
  type        = string
  default     = "~/.ssh/oci_lab.pub"
}

variable "admin_cidr" {
  description = "Your public IP as a /32. SSH is only allowed from here. Never 0.0.0.0/0."
  type        = string

  validation {
    condition     = can(cidrhost(var.admin_cidr, 0)) && var.admin_cidr != "0.0.0.0/0"
    error_message = "admin_cidr must be a valid CIDR and must not be 0.0.0.0/0."
  }
}

variable "alert_email" {
  description = "Email address for OCI Notifications alarms and the budget alert."
  type        = string
}

# ---- Compute (Always Free) -------------------------------------------------
variable "instance_shape" {
  description = "VM.Standard.A1.Flex (Ampere, preferred) or VM.Standard.E2.1.Micro (AMD fallback). Both are Always Free."
  type        = string
  default     = "VM.Standard.A1.Flex"

  validation {
    condition     = contains(["VM.Standard.A1.Flex", "VM.Standard.E2.1.Micro"], var.instance_shape)
    error_message = "Only the two Always Free shapes are allowed, so a typo can't create a paid instance."
  }
}

variable "a1_ocpus" {
  description = "OCPUs for A1.Flex. Always Free cap is 4 OCPUs TOTAL across all A1 instances."
  type        = number
  default     = 1

  validation {
    condition     = var.a1_ocpus >= 1 && var.a1_ocpus <= 2
    error_message = "Keep this lab at 1-2 OCPUs to stay well under the Always Free A1 cap."
  }
}

variable "a1_memory_gbs" {
  description = "Memory for A1.Flex. Always Free cap is 24 GB TOTAL across all A1 instances."
  type        = number
  default     = 6

  validation {
    condition     = var.a1_memory_gbs >= 1 && var.a1_memory_gbs <= 12
    error_message = "Keep this lab at <= 12 GB to stay well under the Always Free A1 cap."
  }
}

variable "boot_volume_gbs" {
  description = "Boot volume size. Always Free block storage is 200 GB TOTAL including all boot volumes."
  type        = number
  default     = 50

  validation {
    condition     = var.boot_volume_gbs >= 47 && var.boot_volume_gbs <= 100
    error_message = "Boot volume must be 47-100 GB (OCI minimum is ~47 GB; 200 GB total is free)."
  }
}

variable "ad_index" {
  description = "Which availability domain to use (0, 1, 2). Change this if you get 'Out of host capacity'."
  type        = number
  default     = 0
}

# ---- Chaos toggle ----------------------------------------------------------
variable "app_port_open" {
  description = "Set false to remove the app's ingress rule (failure experiment #3)."
  type        = bool
  default     = true
}
