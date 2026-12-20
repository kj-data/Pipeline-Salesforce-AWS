variable "aws_region" {
  description = "Region de AWS donde se despliega el entorno"
  type        = string
  default     = "us-east-2"
}

variable "enable_schedule" {
  description = "Activa la ejecucion diaria de la Lambda raw (06:00 UTC) con EventBridge"
  type        = bool
  default     = false
}

variable "environment" {
  description = "Entorno de despliegue; se usa como sufijo de los nombres de los recursos"
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment debe ser dev o prod."
  }
}

variable "image_tag" {
  description = "Etiqueta compartida de las imagenes raw y processed en ECR (v1, v2...)"
  type        = string

  validation {
    condition     = length(trimspace(var.image_tag)) > 0 && var.image_tag != "latest"
    error_message = "image_tag no puede estar vacia ni ser 'latest': usa una version (v1, v2...)."
  }
}

variable "log_retention_days" {
  description = "Dias que se conservan los logs de las Lambdas en CloudWatch"
  type        = number
  default     = 14
}

variable "salesforce_secret_arn" {
  description = "ARN del secreto de Salesforce en AWS Secrets Manager (claves: instance_url, client_id, client_secret)"
  type        = string
}
