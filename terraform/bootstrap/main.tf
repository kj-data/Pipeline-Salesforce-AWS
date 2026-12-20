# =====================================================================
# bootstrap/  -  Bucket S3 que guarda el state remoto de envs/dev y envs/prod
#
# Este directorio usa state LOCAL a proposito: el bucket no puede guardar
# su propio state antes de existir. Su terraform.tfstate esta en .gitignore.
# Si se pierde, se recupera con:
#   terraform import aws_s3_bucket.state <nombre-del-bucket>
# =====================================================================

resource "aws_s3_bucket" "state" {
  bucket = var.state_bucket_name

  # Proteccion: Terraform se niega a destruir el bucket del state.
  # Para eliminarlo al final del proyecto, quita este bloque y ejecuta destroy.
  lifecycle {
    prevent_destroy = true
  }
}

# El versionado permite recuperar un state anterior si uno se corrompe
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket = aws_s3_bucket.state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
