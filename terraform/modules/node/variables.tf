variable "name" {
  description = "Prefix for resource names"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
}

variable "subnet_id" {
  description = "Subnet for the node"
  type        = string
}

variable "security_group_id" {
  description = "Security group for the node"
  type        = string
}

variable "ssh_public_key" {
  description = "Public SSH key"
  type        = string
}
