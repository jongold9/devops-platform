# Runs offline: the AWS provider is mocked, no account needed.
mock_provider "aws" {}

variables {
  admin_cidr     = "203.0.113.10/32"
  ssh_public_key = "ssh-ed25519 AAAA test"
}

run "admin_ports_are_restricted" {
  command = apply

  assert {
    condition = alltrue([
      for rule in ["ssh", "k8s_api"] : module.network.ingress_cidrs[rule] == var.admin_cidr
    ])
    error_message = "SSH and the Kubernetes API must be reachable only from admin_cidr."
  }

  assert {
    condition     = module.node.imds_http_tokens == "required"
    error_message = "The node must require IMDSv2."
  }
}

run "rejects_open_admin_cidr" {
  command = plan

  variables {
    admin_cidr = "0.0.0.0/0"
  }

  expect_failures = [var.admin_cidr]
}
