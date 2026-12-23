variable "region" {
  description = "AWS region"
  type        = string
  default     = "eu-central-1"
}

variable "name" {
  description = "Prefix for resource names"
  type        = string
  default     = "devops-platform"
}

variable "admin_cidr" {
  description = "CIDR allowed to reach SSH and the Kubernetes API, e.g. 203.0.113.10/32"
  type        = string

  validation {
    condition     = can(cidrnetmask(var.admin_cidr)) && !endswith(var.admin_cidr, "/0")
    error_message = "admin_cidr must be a valid IPv4 CIDR and must not be open to the whole internet."
  }
}

variable "ssh_public_key" {
  description = "Public SSH key for the ubuntu user"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type; the monitoring stack needs about 4 GB of RAM"
  type        = string
  default     = "t3.medium"
}
