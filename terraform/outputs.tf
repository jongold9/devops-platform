output "public_ip" {
  description = "Public IP of the k3s node"
  value       = module.node.public_ip
}

output "ansible_inventory" {
  description = "Ready-to-use Ansible inventory"
  value       = <<-EOT
    [k3s]
    ${module.node.public_ip} ansible_user=ubuntu
  EOT
}
