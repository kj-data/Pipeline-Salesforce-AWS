output "bucket_arns" {
  description = "ARN de cada bucket, por capa"
  value       = { for layer, bucket in aws_s3_bucket.this : layer => bucket.arn }
}

output "bucket_ids" {
  description = "Nombre de cada bucket, por capa"
  value       = { for layer, bucket in aws_s3_bucket.this : layer => bucket.id }
}
