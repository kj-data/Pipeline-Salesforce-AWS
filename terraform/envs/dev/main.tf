# =====================================================================
# Pipeline Salesforce -> AWS
#
#   EventBridge (diario) -> Lambda raw       -> bucket raw
#   bucket raw (.json)   -> Lambda processed -> bucket processed
# =====================================================================

module "data_lake" {
  source = "../../modules/data_lake"

  environment = var.environment
}

# ---------------------------------------------------------------------
# Permisos minimos de cada Lambda
# ---------------------------------------------------------------------

# raw: lee el secreto de Salesforce y escribe en el bucket raw
data "aws_iam_policy_document" "raw" {
  statement {
    sid       = "ReadSalesforceSecret"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [var.salesforce_secret_arn]
  }

  statement {
    sid       = "WriteRaw"
    actions   = ["s3:PutObject"]
    resources = ["${module.data_lake.bucket_arns["raw"]}/*"]
  }
}

# processed: lee de raw y escribe en processed (SIN acceso al secreto)
data "aws_iam_policy_document" "processed" {
  statement {
    sid       = "ReadRaw"
    actions   = ["s3:GetObject"]
    resources = ["${module.data_lake.bucket_arns["raw"]}/*"]
  }

  statement {
    sid       = "WriteProcessed"
    actions   = ["s3:PutObject"]
    resources = ["${module.data_lake.bucket_arns["processed"]}/*"]
  }
}

# ---------------------------------------------------------------------
# Las dos Lambdas (imagen de Docker en ECR)
# ---------------------------------------------------------------------

locals {
  lambdas = {
    raw = {
      description = "Extrae Account de Salesforce y lo guarda en el bucket raw"
      timeout     = 300
      policy_json = data.aws_iam_policy_document.raw.json
      environment_variables = {
        RAW_BUCKET_NAME       = module.data_lake.bucket_ids["raw"]
        SALESFORCE_SECRET_ARN = var.salesforce_secret_arn
      }
    }
    processed = {
      description = "Limpia los archivos de raw y los guarda en el bucket processed"
      timeout     = 60
      policy_json = data.aws_iam_policy_document.processed.json
      environment_variables = {
        PROCESSED_BUCKET_NAME = module.data_lake.bucket_ids["processed"]
      }
    }
  }
}

module "lambda" {
  source   = "../../modules/container_lambda"
  for_each = local.lambdas

  name                  = each.key
  environment           = var.environment
  description           = each.value.description
  image_tag             = var.image_tag
  timeout               = each.value.timeout
  policy_json           = each.value.policy_json
  environment_variables = each.value.environment_variables

  log_retention_days = var.log_retention_days
}

# ---------------------------------------------------------------------
# Disparador S3: archivo .json nuevo en raw -> Lambda processed
# No hay bucle: la Lambda escribe en OTRO bucket (processed).
# ---------------------------------------------------------------------

resource "aws_lambda_permission" "allow_s3" {
  statement_id  = "AllowExecutionFromS3"
  action        = "lambda:InvokeFunction"
  function_name = module.lambda["processed"].function_name
  principal     = "s3.amazonaws.com"
  source_arn    = module.data_lake.bucket_arns["raw"]
}

resource "aws_s3_bucket_notification" "raw_trigger" {
  bucket = module.data_lake.bucket_ids["raw"]

  lambda_function {
    lambda_function_arn = module.lambda["processed"].function_arn
    events              = ["s3:ObjectCreated:*"]
    filter_suffix       = ".json"
  }

  depends_on = [aws_lambda_permission.allow_s3]
}
