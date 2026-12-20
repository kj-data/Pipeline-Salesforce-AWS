# State remoto en S3 (bucket creado por terraform/bootstrap).
# El backend no admite variables: los valores van escritos aqui.
terraform {
  backend "s3" {
    bucket       = "pipeline-salesforce-tfstate-523859314548"
    key          = "pipeline-salesforce-aws/prod/terraform.tfstate"
    region       = "us-east-2"
    encrypt      = true
    use_lockfile = true # bloqueo nativo de S3 (Terraform >= 1.10), sin DynamoDB
  }
}
