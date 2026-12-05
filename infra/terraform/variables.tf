variable "hcloud_token" {
  description = "Hetzner Cloud API token with read and write access. Prefer TF_VAR_hcloud_token over a tfvars file."
  type        = string
  sensitive   = true
}

variable "server_name" {
  description = "Name of the server (also used as a prefix for the firewall and SSH key)."
  type        = string
  default     = "web-1"
}

variable "server_type" {
  description = "Hetzner server type. List the current ones with `hcloud server-type list`."
  type        = string
  default     = "cx22"
}

variable "location" {
  description = "Hetzner location, for example nbg1, fsn1, hel1 or ash."
  type        = string
  default     = "nbg1"
}

variable "image" {
  description = "Operating system image. The cloud-init file targets Ubuntu."
  type        = string
  default     = "ubuntu-24.04"
}

variable "deploy_user" {
  description = "Unprivileged Linux user that CI logs in as to deploy."
  type        = string
  default     = "deploy"

  validation {
    condition     = can(regex("^[a-z][a-z0-9_-]{0,30}$", var.deploy_user)) && var.deploy_user != "root"
    error_message = "deploy_user must be a lowercase Linux user name and must not be root."
  }
}

variable "ssh_public_key" {
  description = "Public key authorised for the deploy user (the matching private key goes into the CI secret)."
  type        = string

  validation {
    condition     = can(regex("^(ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp(256|384|521)) ", var.ssh_public_key))
    error_message = "ssh_public_key must be an OpenSSH public key such as 'ssh-ed25519 AAAA... comment'."
  }
}

variable "admin_cidrs" {
  description = "CIDR ranges allowed to reach SSH (port 22), for example your office or VPN address. There is deliberately no default."
  type        = list(string)

  validation {
    condition     = length(var.admin_cidrs) > 0 && alltrue([for c in var.admin_cidrs : can(cidrhost(c, 0))])
    error_message = "admin_cidrs must contain at least one valid CIDR, for example 203.0.113.10/32."
  }
}

variable "labels" {
  description = "Extra labels added to every resource."
  type        = map(string)
  default     = {}
}
