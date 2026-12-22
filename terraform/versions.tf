# Sets which Terraform and Oracle plugin versions to use.
terraform {
  required_version = ">= 1.5.0"

  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 6.0.0"
    }
  }

  # State is local on purpose (single operator). It is gitignored.
}

# Auth comes from ~/.oci/config (API key profile). No OCIDs, fingerprints,
# or key paths live in this repo.
provider "oci" {
  region              = var.region
  config_file_profile = var.oci_profile
}
