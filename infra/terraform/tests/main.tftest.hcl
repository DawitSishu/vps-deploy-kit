# Offline tests: the hcloud provider is mocked, so no token or network access is needed.
# Run with `terraform test` from this directory (after `terraform init -backend=false`).

mock_provider "hcloud" {
  # The server resource expects numeric firewall IDs, so give the mocks numeric-looking IDs.
  mock_resource "hcloud_firewall" {
    defaults = {
      id = "1001"
    }
  }

  mock_resource "hcloud_ssh_key" {
    defaults = {
      id = "2002"
    }
  }
}

variables {
  hcloud_token   = "not-a-real-token"
  ssh_public_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIExampleExampleExampleExampleExampleExample ci-deploy"
  admin_cidrs    = ["203.0.113.10/32"]
}

run "ssh_is_limited_to_admin_networks" {
  command = plan

  assert {
    condition = anytrue([
      for r in hcloud_firewall.web.rule :
      r.port == "22" && r.protocol == "tcp" && r.source_ips == toset(["203.0.113.10/32"])
    ])
    error_message = "SSH must only be open to admin_cidrs."
  }

  assert {
    condition     = length([for r in hcloud_firewall.web.rule : r if r.port == "22" && contains(r.source_ips, "0.0.0.0/0")]) == 0
    error_message = "SSH must not be open to the world."
  }
}

run "only_expected_ports_are_open" {
  command = plan

  assert {
    condition     = toset([for r in hcloud_firewall.web.rule : r.protocol == "icmp" ? "icmp" : r.port]) == toset(["22", "80", "443", "icmp"])
    error_message = "The firewall should expose exactly SSH, HTTP, HTTPS and ICMP."
  }
}

run "cloud_init_hardens_the_host" {
  command = plan

  variables {
    deploy_user = "shipper"
  }

  assert {
    condition     = startswith(hcloud_server.web.user_data, "#cloud-config")
    error_message = "user_data must be a cloud-config document."
  }

  assert {
    condition     = strcontains(hcloud_server.web.user_data, "name: shipper") && strcontains(hcloud_server.web.user_data, "AllowUsers shipper")
    error_message = "The deploy user must be created and be the only SSH user."
  }

  assert {
    condition     = strcontains(hcloud_server.web.user_data, "PasswordAuthentication no") && strcontains(hcloud_server.web.user_data, "PermitRootLogin no")
    error_message = "Password and root SSH logins must be disabled."
  }

  assert {
    condition     = strcontains(hcloud_server.web.user_data, "ssh-ed25519 AAAAC3")
    error_message = "The deploy key must be installed for the deploy user."
  }
}

run "cloud_init_is_valid_yaml" {
  command = plan

  assert {
    condition     = can(yamldecode(hcloud_server.web.user_data)) && yamldecode(hcloud_server.web.user_data).users[0].name == "deploy"
    error_message = "The rendered cloud-init must parse as YAML."
  }
}

run "rejects_a_non_ssh_public_key" {
  command = plan

  variables {
    ssh_public_key = "this is not a key"
  }

  expect_failures = [var.ssh_public_key]
}

run "rejects_root_as_deploy_user" {
  command = plan

  variables {
    deploy_user = "root"
  }

  expect_failures = [var.deploy_user]
}

run "requires_at_least_one_admin_cidr" {
  command = plan

  variables {
    admin_cidrs = []
  }

  expect_failures = [var.admin_cidrs]
}

run "rejects_malformed_cidrs" {
  command = plan

  variables {
    admin_cidrs = ["not-a-cidr"]
  }

  expect_failures = [var.admin_cidrs]
}

run "outputs_a_ssh_command" {
  command = apply

  assert {
    condition     = startswith(output.ssh_command, "ssh deploy@")
    error_message = "The ssh_command output should log in as the deploy user."
  }
}
