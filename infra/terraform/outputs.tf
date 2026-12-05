output "ipv4_address" {
  description = "Public IPv4 address. Create an A record for your domain pointing here."
  value       = hcloud_server.web.ipv4_address
}

output "ipv6_address" {
  description = "Public IPv6 address. Create an AAAA record for your domain pointing here."
  value       = hcloud_server.web.ipv6_address
}

output "ssh_command" {
  description = "Command to log in as the deploy user."
  value       = "ssh ${var.deploy_user}@${hcloud_server.web.ipv4_address}"
}
