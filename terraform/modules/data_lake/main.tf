# =====================================================================
# modules/data_lake  -  Un bucket S3 por capa del data lake
#
# Cada bucket tiene versionado, cifrado, bloqueo de acceso publico y una
# regla que borra las versiones antiguas a los 30 dias. Los archivos
# actuales NO se borran (raw es el respaldo del pipeline).
# =====================================================================

resource "aws_s3_bucket" "this" {
  for_each = var.layers

  bucket        = "${var.bucket_prefix}-${each.key}-${var.environment}"
  force_destroy = false

  tags = {
    Project     = "SalesforceSync"
    Environment = var.environment
    ManagedBy   = "Terraform"
    Layer       = each.key
  }
}

resource "aws_s3_bucket_versioning" "this" {
  for_each = aws_s3_bucket.this

  bucket = each.value.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  for_each = aws_s3_bucket.this

  bucket = each.value.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Impide que los buckets se hagan publicos por error
resource "aws_s3_bucket_public_access_block" "this" {
  for_each = aws_s3_bucket.this

  bucket = each.value.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "this" {
  for_each = aws_s3_bucket.this

  bucket = each.value.id

  rule {
    id     = "limpiar-versiones-antiguas"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.this]
}
