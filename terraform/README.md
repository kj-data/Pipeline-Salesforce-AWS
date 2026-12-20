# Infraestructura (Terraform)

Infraestructura serverless del pipeline Salesforce → AWS, en `us-east-2`:

```
EventBridge (diario, 06:00 UTC) ──▶ Lambda salesforce-raw-<env> ──▶ s3://mi-salesforce-raw-<env>
                                     (lee el secreto en Secrets Manager)        │ evento .json
                                                                                ▼
                                    s3://mi-salesforce-processed-<env> ◀── Lambda salesforce-processed-<env>
```

Las dos Lambdas se ejecutan como imágenes de Docker guardadas en ECR.

## Estructura

```
terraform/
├── bootstrap/                  Bucket S3 del state remoto (state local, ver más abajo)
├── modules/
│   ├── data_lake/              Un bucket por capa: versionado, cifrado, sin acceso público, ciclo de vida
│   └── container_lambda/       ECR + rol IAM con permisos mínimos + Lambda (imagen) + logs
└── envs/
    ├── dev/                    Entorno desplegado
    └── prod/                   Esqueleto: solo se valida, no se despliega
```

- **Un directorio por entorno.** Cada uno tiene su propio backend, sus variables y su secreto. Para crear un entorno se copia `envs/dev` sin `moved.tf` y se cambia la `key` del backend.
- **State remoto** en `s3://pipeline-salesforce-tfstate-523859314548/pipeline-salesforce-aws/<env>/terraform.tfstate`, con bloqueo nativo de S3 (`use_lockfile`, sin DynamoDB).
- **Permisos mínimos:** la Lambda raw solo puede leer el secreto y escribir en raw. La Lambda processed solo puede leer de raw y escribir en processed, y no tiene acceso al secreto.
- **Imágenes inmutables:** cada versión nueva necesita una etiqueta nueva (`v2`, `v3`…), compartida por las dos Lambdas.

## Requisitos

- Terraform `>= 1.10, < 2.0` y AWS CLI v2 con sesión iniciada en la cuenta `523859314548`: `aws sts get-caller-identity`
- Docker Desktop
- Un secreto en Secrets Manager con las claves `instance_url`, `client_id` y `client_secret`. **Se gestiona fuera de Terraform** para que las credenciales no acaben en el state.

## Primer despliegue

```powershell
# 1. Bucket del state (una sola vez por cuenta)
cd terraform\bootstrap
terraform init
terraform apply

# 2. Entorno
cd ..\envs\dev
Copy-Item terraform.tfvars.example terraform.tfvars   # y rellena los valores
terraform init
terraform plan
terraform apply
```

En un entorno **nuevo**, las imágenes tienen que existir en ECR antes de crear las Lambdas:

```powershell
terraform apply -target='module.lambda["raw"].aws_ecr_repository.this' -target='module.lambda["processed"].aws_ecr_repository.this'
# publicar las imágenes (siguiente sección) y luego:
terraform apply
```

## Publicar una versión nueva de las Lambdas

Desde la raíz del repositorio, con una etiqueta que **no exista** todavía en ECR:

```powershell
$tag = "v3"
$registry = "523859314548.dkr.ecr.us-east-2.amazonaws.com"

# Si inicias sesión con `aws login`, el helper ecr-login de Docker no puede leer esas
# credenciales. Expórtalas a la sesión de PowerShell (caducan; repite si hace falta):
aws configure export-credentials --format powershell | Invoke-Expression

docker build --platform linux/amd64 --provenance=false -t "$registry/salesforce-raw-dev:$tag" scripts/script1
docker build --platform linux/amd64 --provenance=false -t "$registry/salesforce-processed-dev:$tag" scripts/script2
docker push "$registry/salesforce-raw-dev:$tag"
docker push "$registry/salesforce-processed-dev:$tag"
```

- `--platform linux/amd64` debe coincidir con `architectures = ["x86_64"]` de la Lambda.
- `--provenance=false` evita que Docker genere un índice multiplataforma, que Lambda rechaza.

Después, cambia `image_tag` en `envs/dev/terraform.tfvars` y aplica:

```powershell
cd terraform\envs\dev
terraform plan -out=release.tfplan   # debe mostrar solo el cambio de image_uri en las Lambdas
terraform apply release.tfplan
```

## Probar el pipeline

```powershell
aws lambda invoke --function-name salesforce-raw-dev --region us-east-2 salida.json
```

Debe responder con `StatusCode 200`. Unos segundos después, el mismo archivo aparece en el bucket processed.

## Activar la ejecución diaria

Está desactivada para no generar costes. Para activarla, añade `enable_schedule = true` en `terraform.tfvars` y ejecuta `terraform apply`.

## Validar sin desplegar

```powershell
terraform fmt -recursive -check terraform
cd terraform\envs\prod
terraform init -backend=false
terraform validate
```

## Notas

- **El state de `bootstrap/` es local** y está en `.gitignore`: el bucket no puede guardar su propio state antes de existir. Si se pierde, se recupera con `terraform import aws_s3_bucket.state pipeline-salesforce-tfstate-523859314548`.
- **El bucket del state tiene `prevent_destroy`.** Para eliminarlo al final del proyecto, quita ese bloque en `bootstrap/main.tf` y ejecuta `terraform destroy` en `bootstrap/`, solo cuando ya no quede ningún entorno.
- **Los buckets de datos tienen `force_destroy = false`.** Antes de un `terraform destroy` hay que vaciarlos a mano, incluidas todas las versiones de los objetos.
- **`envs/dev/moved.tf`** registra la migración desde la antigua configuración plana (diciembre de 2026). Se puede borrar: ya está aplicada.
- **El secreto de dev se llama `prod/salesforce/oauth`** por razones históricas. Secrets Manager no permite renombrarlo, y la Lambda lo localiza por ARN (`SALESFORCE_SECRET_ARN`), así que el nombre no afecta al funcionamiento.
