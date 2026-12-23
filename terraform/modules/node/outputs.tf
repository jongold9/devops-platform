output "public_ip" {
  description = "Elastic IP of the node"
  value       = aws_eip.this.public_ip
}

output "imds_http_tokens" {
  description = "Instance metadata token mode"
  value       = aws_instance.this.metadata_options[0].http_tokens
}
