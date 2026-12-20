output "function_arn" {
  description = "ARN de la funcion Lambda"
  value       = module.function.lambda_function_arn
}

output "function_name" {
  description = "Nombre de la funcion Lambda"
  value       = module.function.lambda_function_name
}

output "repository_url" {
  description = "URL del repositorio ECR donde se suben las imagenes"
  value       = aws_ecr_repository.this.repository_url
}

output "role_arn" {
  description = "ARN del rol IAM que usa la Lambda"
  value       = aws_iam_role.this.arn
}
