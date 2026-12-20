output "state_bucket_name" {
  description = "Nombre del bucket del state; debe coincidir con el bucket de envs/*/backend.tf"
  value       = aws_s3_bucket.state.id
}
