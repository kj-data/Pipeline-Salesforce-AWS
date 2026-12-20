# =====================================================================
# modules/container_lambda  -  Una Lambda que ejecuta una imagen de Docker
#
# Crea: repositorio ECR (+ politica de ciclo de vida), rol IAM con su
# politica minima, y la funcion Lambda con su grupo de logs.
#
# La imagen <repositorio>:<image_tag> debe existir en ECR ANTES de crear
# la Lambda. En un entorno nuevo:
#   1. terraform apply -target='module.lambda["<name>"].aws_ecr_repository.this'
#   2. construir y subir la imagen
#   3. terraform apply
# =====================================================================

resource "aws_ecr_repository" "this" {
  name                 = "salesforce-${var.name}-${var.environment}"
  image_tag_mutability = var.image_tag_mutability
  force_delete         = true # solo para practicar: permite borrar aunque tenga imagenes

  image_scanning_configuration {
    scan_on_push = true
  }
}

# Conserva solo las 5 imagenes mas recientes para no acumular costos
resource "aws_ecr_lifecycle_policy" "this" {
  repository = aws_ecr_repository.this.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Conservar las 5 imagenes mas recientes"
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = 5
        }
        action = { type = "expire" }
      }
    ]
  })
}

module "function" {
  source  = "terraform-aws-modules/lambda/aws"
  version = "8.7.0"

  function_name = "salesforce-${var.name}-${var.environment}"
  description   = var.description

  # En vez de un zip, usamos la imagen de Docker guardada en ECR
  create_package = false
  package_type   = "Image"
  image_uri      = "${aws_ecr_repository.this.repository_url}:${var.image_tag}"
  architectures  = ["x86_64"] # debe coincidir con --platform linux/amd64 al construir la imagen

  timeout     = var.timeout
  memory_size = var.memory_size

  environment_variables = var.environment_variables

  cloudwatch_logs_retention_in_days = var.log_retention_days

  create_role = false
  lambda_role = aws_iam_role.this.arn

  depends_on = [
    aws_iam_role_policy_attachment.custom,
    aws_iam_role_policy_attachment.logs,
  ]
}
