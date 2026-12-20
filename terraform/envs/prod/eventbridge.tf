# Ejecucion diaria de la Lambda raw. Desactivada por defecto (enable_schedule = false).

resource "aws_cloudwatch_event_rule" "every_day" {
  name                = "salesforce-sync-daily-schedule-${var.environment}"
  description         = "Dispara la sincronizacion con Salesforce cada dia"
  schedule_expression = "cron(0 6 * * ? *)" # todos los dias a las 06:00 UTC
  state               = var.enable_schedule ? "ENABLED" : "DISABLED"
}

resource "aws_cloudwatch_event_target" "trigger_lambda" {
  rule      = aws_cloudwatch_event_rule.every_day.name
  target_id = "SalesforceSyncLambda"
  arn       = module.lambda["raw"].function_arn
}

resource "aws_lambda_permission" "allow_eventbridge" {
  statement_id  = "AllowExecutionFromCloudWatch"
  action        = "lambda:InvokeFunction"
  function_name = module.lambda["raw"].function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.every_day.arn
}
