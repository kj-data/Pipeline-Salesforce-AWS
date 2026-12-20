variable "description" {
  description = "Descripcion de la funcion Lambda"
  type        = string
}

variable "environment" {
  description = "Entorno de despliegue (dev, prod); se usa como sufijo de los nombres"
  type        = string
}

variable "environment_variables" {
  description = "Variables de entorno que recibe la Lambda"
  type        = map(string)
  default     = {}
}

variable "image_tag" {
  description = "Etiqueta de la imagen en ECR que ejecuta la Lambda"
  type        = string
}

variable "image_tag_mutability" {
  description = "MUTABLE o IMMUTABLE; con IMMUTABLE cada version nueva exige una etiqueta nueva"
  type        = string
  default     = "IMMUTABLE"

  validation {
    condition     = contains(["MUTABLE", "IMMUTABLE"], var.image_tag_mutability)
    error_message = "image_tag_mutability debe ser MUTABLE o IMMUTABLE."
  }
}

variable "log_retention_days" {
  description = "Dias que se conservan los logs en CloudWatch; null los conserva para siempre"
  type        = number
  default     = 14
}

variable "memory_size" {
  description = "Memoria de la Lambda en MB"
  type        = number
  default     = 256
}

variable "name" {
  description = "Nombre corto de la Lambda (raw, processed); forma salesforce-<name>-<entorno>"
  type        = string
}

variable "policy_json" {
  description = "Politica IAM (JSON) con los permisos especificos de esta Lambda"
  type        = string
}

variable "timeout" {
  description = "Tiempo maximo de ejecucion en segundos"
  type        = number
  default     = 60
}
