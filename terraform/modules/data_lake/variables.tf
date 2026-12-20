variable "bucket_prefix" {
  description = "Prefijo del nombre de los buckets: <prefijo>-<capa>-<entorno>"
  type        = string
  default     = "mi-salesforce"
}

variable "environment" {
  description = "Entorno de despliegue (dev, prod); se usa como sufijo de los nombres"
  type        = string
}

variable "layers" {
  description = "Capas del data lake; se crea un bucket por capa"
  type        = set(string)
  default     = ["raw", "processed"]
}
