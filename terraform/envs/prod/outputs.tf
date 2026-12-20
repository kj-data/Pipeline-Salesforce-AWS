output "bucket_names" {
  description = "Nombre de cada bucket del data lake, por capa"
  value       = module.data_lake.bucket_ids
}

output "ecr_repository_urls" {
  description = "URL de cada repositorio ECR, por Lambda; se usan para subir las imagenes"
  value       = { for name, lambda in module.lambda : name => lambda.repository_url }
}

output "lambda_function_names" {
  description = "Nombre de cada funcion Lambda, por paso del pipeline"
  value       = { for name, lambda in module.lambda : name => lambda.function_name }
}
