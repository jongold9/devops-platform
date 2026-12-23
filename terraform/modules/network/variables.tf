variable "name" {
  description = "Prefix for resource names"
  type        = string
}

variable "admin_cidr" {
  description = "CIDR allowed to reach SSH and the Kubernetes API"
  type        = string
}
