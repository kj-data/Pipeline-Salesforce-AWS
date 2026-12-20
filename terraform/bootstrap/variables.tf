variable "aws_region" {
  description = "Region de AWS donde se crea el bucket del state"
  type        = string
  default     = "us-east-2"
}

variable "state_bucket_name" {
  description = "Nombre del bucket S3 que guarda el state remoto de todos los entornos"
  type        = string
  default     = "pipeline-salesforce-tfstate-523859314548"
}
