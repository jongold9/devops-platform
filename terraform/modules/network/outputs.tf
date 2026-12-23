output "subnet_id" {
  description = "Public subnet ID, available once its internet route exists"
  # Through the association, so the node and its Elastic IP are destroyed before the gateway.
  value = aws_route_table_association.public.subnet_id
}

output "security_group_id" {
  description = "Node security group ID"
  value       = aws_security_group.node.id
}

output "ingress_cidrs" {
  description = "Allowed source CIDR per ingress rule"
  value       = { for k, rule in aws_vpc_security_group_ingress_rule.node : k => rule.cidr_ipv4 }
}
