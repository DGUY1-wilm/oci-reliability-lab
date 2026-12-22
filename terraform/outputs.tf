# Prints the server's address and other useful info when done.
output "public_ip" {
  value = oci_core_instance.app.public_ip
}

output "app_url" {
  value = "http://${oci_core_instance.app.public_ip}:${local.app_port}/"
}

output "health_url" {
  value = "http://${oci_core_instance.app.public_ip}:${local.app_port}/health"
}

output "ssh_command" {
  value = "ssh -i ~/.ssh/oci_lab opc@${oci_core_instance.app.public_ip}"
}

output "image_used" {
  value = data.oci_core_images.ol9.images[0].display_name
}

output "availability_domain" {
  value = local.ad_name
}
