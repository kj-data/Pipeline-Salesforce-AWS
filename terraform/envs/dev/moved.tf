# =====================================================================
# moved.tf  -  Migracion desde la raiz plana terraform/ (dic. 2026)
#
# Cada bloque le dice a Terraform que un recurso ya existente cambio de
# direccion en el codigo, para que lo RENOMBRE en el state en vez de
# destruirlo y crearlo de nuevo. Se puede borrar este archivo cuando
# todos los entornos que lo necesitan hayan aplicado la migracion.
# =====================================================================

# ---- Buckets S3 -> module.data_lake ----
moved {
  from = aws_s3_bucket.data
  to   = module.data_lake.aws_s3_bucket.this
}

moved {
  from = aws_s3_bucket_versioning.versioning
  to   = module.data_lake.aws_s3_bucket_versioning.this
}

moved {
  from = aws_s3_bucket_server_side_encryption_configuration.encryption
  to   = module.data_lake.aws_s3_bucket_server_side_encryption_configuration.this
}

moved {
  from = aws_s3_bucket_public_access_block.block
  to   = module.data_lake.aws_s3_bucket_public_access_block.this
}

moved {
  from = aws_s3_bucket_lifecycle_configuration.lifecycle
  to   = module.data_lake.aws_s3_bucket_lifecycle_configuration.this
}

# ---- ECR -> module.lambda[...] ----
moved {
  from = aws_ecr_repository.lambda["raw"]
  to   = module.lambda["raw"].aws_ecr_repository.this
}

moved {
  from = aws_ecr_repository.lambda["processed"]
  to   = module.lambda["processed"].aws_ecr_repository.this
}

moved {
  from = aws_ecr_lifecycle_policy.lambda["raw"]
  to   = module.lambda["raw"].aws_ecr_lifecycle_policy.this
}

moved {
  from = aws_ecr_lifecycle_policy.lambda["processed"]
  to   = module.lambda["processed"].aws_ecr_lifecycle_policy.this
}

# ---- IAM -> module.lambda[...] ----
moved {
  from = aws_iam_role.raw_exec
  to   = module.lambda["raw"].aws_iam_role.this
}

moved {
  from = aws_iam_role.processed_exec
  to   = module.lambda["processed"].aws_iam_role.this
}

moved {
  from = aws_iam_policy.raw_custom
  to   = module.lambda["raw"].aws_iam_policy.this
}

moved {
  from = aws_iam_policy.processed_custom
  to   = module.lambda["processed"].aws_iam_policy.this
}

moved {
  from = aws_iam_role_policy_attachment.raw_custom_attach
  to   = module.lambda["raw"].aws_iam_role_policy_attachment.custom
}

moved {
  from = aws_iam_role_policy_attachment.processed_custom_attach
  to   = module.lambda["processed"].aws_iam_role_policy_attachment.custom
}

moved {
  from = aws_iam_role_policy_attachment.raw_logs
  to   = module.lambda["raw"].aws_iam_role_policy_attachment.logs
}

moved {
  from = aws_iam_role_policy_attachment.processed_logs
  to   = module.lambda["processed"].aws_iam_role_policy_attachment.logs
}

# ---- Lambdas (modulo publico) -> module.lambda[...].module.function ----
moved {
  from = module.lambda_raw
  to   = module.lambda["raw"].module.function
}

moved {
  from = module.lambda_processed
  to   = module.lambda["processed"].module.function
}

# Sin bloque moved (misma direccion que antes):
#   aws_s3_bucket_notification.raw_trigger, aws_lambda_permission.allow_s3,
#   aws_cloudwatch_event_rule.every_day, aws_cloudwatch_event_target.trigger_lambda,
#   aws_lambda_permission.allow_eventbridge
#
# Sin declarar a proposito (se DESTRUYEN, eran huerfanos con permisos amplios):
#   aws_iam_role.lambda_exec, aws_iam_policy.lambda_custom,
#   aws_iam_role_policy_attachment.lambda_custom_attach,
#   aws_iam_role_policy_attachment.lambda_logs
