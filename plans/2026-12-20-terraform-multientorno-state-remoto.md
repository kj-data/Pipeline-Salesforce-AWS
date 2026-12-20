# Terraform multi-entorno con state remoto: documento de diseño

Fecha: 2026-12-20 · Origen: Propuesta 2 (conversación) · Investigación: [research/2026-12-20-panorama-del-proyecto.md](../research/2026-12-20-panorama-del-proyecto.md)

## Current Context
- Toda la infraestructura vive en un único directorio plano, `terraform/`: `s3.tf`, `ecr.tf`, `iam.tf`, `lambda.tf`, `eventbridge.tf` y `variables.tf`. El state es local (`terraform/terraform.tfstate`, serial 99) y está desplegado en `us-east-2` con `environment = "dev"`.
- Recursos desplegados: 2 buckets S3 (raw, processed) con versionado, cifrado, bloqueo de acceso público y ciclo de vida; 2 repositorios ECR; 2 Lambdas basadas en imagen (módulo `terraform-aws-modules/lambda/aws` 8.7.0) con un rol cada una; un disparador S3 → processed y una regla de EventBridge (desactivada) → raw.
- Problemas detectados (research §5 y verificación del 2026-12-20):
  - No hay bloque `terraform {}` (versiones), y el `provider` está dentro de `s3.tf`.
  - El state es local, sin bloqueo ni respaldo.
  - El rol `lambda_exec` y la política `lambda_custom` (`terraform/iam.tf:11-52`) están desplegados pero no se usan, y tienen permisos amplios.
  - ECR usa etiquetas `MUTABLE` con `image_tag = "v1"`: si se vuelve a subir la misma etiqueta, la Lambda no se actualiza.
  - Los logs de CloudWatch no tienen retención (el módulo usa `null` por defecto).
  - El nombre del secreto y la región están fijos en `scripts/script1/raw.py:36-37,154` y pueden quedar desalineados con `var.salesforce_secret_arn`.
  - La regla de EventBridge no lleva sufijo de entorno (`terraform/eventbridge.tf:2`).
  - El output no tiene `description`, `image_tag` está declarada en `ecr.tf`, `environment` no tiene `validation`, y `terraform fmt` falla en 2 archivos.
  - Quedan restos sin uso: `terraform/src/main.py` y `terraform/builds/`.

## Requirements

### Functional Requirements
- Separar la configuración en **módulos reutilizables** y en **un directorio raíz por entorno** (`envs/dev`, `envs/prod`).
- Guardar el state de cada entorno en **S3 con bloqueo nativo** (`use_lockfile`), con una clave distinta por entorno.
- Migrar la infraestructura de `dev` ya desplegada **sin recrear** buckets, repositorios ECR, roles ni Lambdas.
- Incluir las correcciones de la Propuesta 1, **excepto tags**:
  - eliminar el rol y la política huérfanos;
  - pasar a etiquetas ECR inmutables;
  - fijar una retención de logs;
  - pasar el secreto y la región a la Lambda raw por variables de entorno;
  - añadir el sufijo de entorno a la regla de EventBridge;
  - completar `validation`, descripciones y `fmt`;
  - borrar los restos sin uso.
- Que la regla de EventBridge se pueda activar o desactivar por entorno mediante una variable.

### Non-Functional Requirements
- Seguir la guía de estilo de HashiCorp (skill `terraform-style-guide`): estructura estándar de archivos, variables con `type` y `description`, outputs con `description` y versiones fijadas.
- Seguridad:
  - mínimo privilegio por Lambda;
  - el bucket de state debe tener versionado, cifrado y bloqueo de acceso público;
  - nada sensible en git: `*.tfvars` y `*.tfstate` ya están ignorados en `.gitignore`.
- **Fuera de alcance:** tags y `default_tags` (los tags que ya tienen los buckets se mantienen tal cual para no generar diferencias), la capa `curated/` y la Lambda de scoring, CI, y desplegar `prod`.

## Design Decisions

### 0. Decisiones confirmadas (grill-me, 2026-12-20)
- ¿Misma cuenta AWS para dev y prod? → Sí, la misma cuenta; prod nunca se despliega (proyecto pedagógico, ahorrar costes)
- ¿Crear envs/prod? → Sí, como esqueleto que solo se valida (`terraform init -backend=false` + `terraform validate`; coste cero, no crea state)
- ¿Secreto de dev? → Se mantiene `prod/salesforce/oauth`, gestionado fuera de Terraform; su ARN llega a la Lambda por variable de entorno (renombrar exige recrearlo y pagar por dos secretos)
- ¿Nombre del bucket de state? → `pipeline-salesforce-tfstate-523859314548`, escrito directamente en `backend.tf` (único y sin pasos extra; el ID de cuenta no es secreto)
- ¿Etiqueta de imagen por Lambda o compartida? → Compartida: una sola `var.image_tag` (las dos imágenes se versionan juntas; cada versión publica raw y processed)
- ¿force_destroy configurable para destruir dev? → No; los buckets mantienen `force_destroy = false` (más seguro; se vacían a mano antes de destruir)
- ¿Sufijo de entorno en la regla de EventBridge? → Sí, `salesforce-sync-daily-schedule-${var.environment}`; se recrea sin impacto (evita el choque latente con prod)
- ¿Retención de logs? → 14 días, configurable con `log_retention_days` (cambio in-place)
- ¿required_version? → `">= 1.10, < 2.0"` y `aws "~> 6.0"` (requisito real de `use_lockfile`, sin forzar actualización)
- ¿Migración y correcciones juntas? → No: dos `apply` separados (Fase 3 solo migra; Fase 4 corrige), para que el plan de migración sea verificable

### 1. Entornos: un directorio por entorno, no workspaces
Se crean `envs/dev` y `envs/prod` como raíces independientes porque:
- Cada entorno tiene su propio backend, sus `tfvars` y su secreto, y es explícito qué se aplica dónde.
- Los workspaces comparten código y backend, y es fácil aplicar en el entorno equivocado.
- `envs/prod` se crea pero **no se aplica** en este cambio: queda como demostración y se despliega solo cuando haga falta.

### 2. State remoto: bucket S3 con `use_lockfile`, creado por una raíz `bootstrap/`
- Desde Terraform 1.10 el bloqueo nativo de S3 sustituye a DynamoDB: es una tabla menos que mantener.
- El bucket de state no puede guardar su propio state antes de existir. Por eso `bootstrap/` usa state **local**, ignorado por git. Es un patrón estándar, y si se pierde ese archivo se puede recuperar con `terraform import`.
- Una clave por entorno: `pipeline-salesforce-aws/<env>/terraform.tfstate`.
- El bucket tiene versionado (permite recuperar states anteriores), cifrado AES256, bloqueo de acceso público y `prevent_destroy`.

### 3. Módulos propios: `data_lake` y `container_lambda`
- `data_lake` agrupa los buckets por capa con toda su configuración. Acepta una lista de capas, así que añadir `curated` más adelante es cambiar una línea.
- `container_lambda` agrupa ECR, su política de ciclo de vida, el rol IAM, la política IAM y la Lambda. Las dos Lambdas actuales tienen exactamente esa forma, y una futura Lambda de scoring reutilizaría el módulo.
- El cableado entre componentes queda en `envs/<env>/main.tf`: la notificación S3 → processed, EventBridge → raw y los permisos de invocación. Así los módulos no dependen unos de otros.
- Alternativa descartada: un módulo grande para todo el pipeline. Ocultaría demasiado y no se podría reutilizar.

### 4. Migración sin recrear: bloques `moved` + `init -migrate-state`
- Se copia `terraform/terraform.tfstate` a `envs/dev/` y se ejecuta `terraform init -migrate-state`, que sube el state al backend S3.
- Un archivo `envs/dev/moved.tf` mapea cada dirección antigua a la nueva dentro de los módulos, con lo que Terraform renombra en el state en vez de destruir y crear.
- Se mantienen **exactamente** los nombres reales en AWS: `mi-salesforce-<capa>-<env>`, `salesforce-<nombre>-<env>`, `salesforce-<nombre>-exec-<env>` y `salesforce-<nombre>-custom-<env>`. Cambiar cualquiera de ellos obligaría a recrear el recurso.
- **Cambios destructivos aceptados:**
  - Se destruyen el rol huérfano `lambda_exec`, la política `lambda_custom` y sus 2 attachments. Es lo buscado.
  - Se reemplaza la regla de EventBridge al añadir el sufijo `-dev`, porque `name` obliga a recrear el recurso. Con ella se reemplazan también su target y su permiso. Es aceptable porque la regla está desactivada.

### 5. Imágenes inmutables con etiqueta por versión
- `image_tag_mutability = "IMMUTABLE"`, y `image_tag` pasa a ser una variable **obligatoria** (sin valor por defecto) en `envs/<env>`.
- Convención: `v2`, `v3`… o el SHA corto del commit. Una etiqueta nueva cambia `image_uri`, y eso hace que Terraform actualice la Lambda.
- Se añade una validación que exige que la etiqueta no esté vacía y que no sea `latest`.

## Technical Design

### 1. Core Components

`modules/container_lambda` (interfaz):
```hcl
variable "name"                { type = string }                  # "raw" | "processed"
variable "environment"         { type = string }
variable "description"         { type = string }
variable "image_tag"           { type = string }
variable "policy_json"         { type = string }                  # permisos específicos de la Lambda
variable "environment_variables" { type = map(string), default = {} }
variable "timeout"             { type = number, default = 60 }
variable "memory_size"         { type = number, default = 256 }
variable "log_retention_days"  { type = number, default = 14 }

# Recursos: aws_ecr_repository.this, aws_ecr_lifecycle_policy.this,
#           aws_iam_role.this, aws_iam_policy.this,
#           aws_iam_role_policy_attachment.custom / .logs,
#           module "lambda" (terraform-aws-modules/lambda/aws 8.7.0)
# Outputs:   function_name, function_arn, repository_url, role_arn
```

`modules/data_lake` (interfaz):
```hcl
variable "environment"   { type = string }
variable "bucket_prefix" { type = string, default = "mi-salesforce" }
variable "layers"        { type = set(string), default = ["raw", "processed"] }
# Recursos: aws_s3_bucket.this[capa] + versioning/encryption/public_access_block/lifecycle (.this[capa])
# Mantiene los tags actuales del bucket sin cambios (Project, Environment, ManagedBy, Layer)
# Outputs:   bucket_ids (map), bucket_arns (map)
```

`envs/<env>` (variables, en orden alfabético):
`aws_region` (default `us-east-2`), `enable_schedule` (bool, default `false`), `environment` (con `validation` contra `["dev","prod"]`), `image_tag` (obligatoria, con validación), `log_retention_days` (default 14), `salesforce_secret_arn`.

### 2. Data Models
Mapa de migración del state (`envs/dev/moved.tf`):

| Dirección actual | Dirección nueva |
|---|---|
| `aws_s3_bucket.data[k]` | `module.data_lake.aws_s3_bucket.this[k]` |
| `aws_s3_bucket_versioning.versioning[k]` | `module.data_lake.aws_s3_bucket_versioning.this[k]` |
| `aws_s3_bucket_server_side_encryption_configuration.encryption[k]` | `module.data_lake.aws_s3_bucket_server_side_encryption_configuration.this[k]` |
| `aws_s3_bucket_public_access_block.block[k]` | `module.data_lake.aws_s3_bucket_public_access_block.this[k]` |
| `aws_s3_bucket_lifecycle_configuration.lifecycle[k]` | `module.data_lake.aws_s3_bucket_lifecycle_configuration.this[k]` |
| `aws_ecr_repository.lambda["raw"]` / `["processed"]` | `module.lambda_raw.aws_ecr_repository.this` / `module.lambda_processed.…` |
| `aws_ecr_lifecycle_policy.lambda["raw"]` / `["processed"]` | `module.lambda_<n>.aws_ecr_lifecycle_policy.this` |
| `aws_iam_role.raw_exec` / `processed_exec` | `module.lambda_<n>.aws_iam_role.this` |
| `aws_iam_policy.raw_custom` / `processed_custom` | `module.lambda_<n>.aws_iam_policy.this` |
| `aws_iam_role_policy_attachment.<n>_custom_attach` | `module.lambda_<n>.aws_iam_role_policy_attachment.custom` |
| `aws_iam_role_policy_attachment.<n>_logs` | `module.lambda_<n>.aws_iam_role_policy_attachment.logs` |
| `module.lambda_raw` / `module.lambda_processed` | `module.lambda_raw.module.lambda` / `module.lambda_processed.module.lambda` |
| `aws_s3_bucket_notification.raw_trigger` | `aws_s3_bucket_notification.raw_trigger` (sin cambio) |
| `aws_lambda_permission.allow_s3` | sin cambio |
| `aws_cloudwatch_event_*`, `aws_lambda_permission.allow_eventbridge` | sin cambio de dirección (se reemplazan por el nuevo nombre) |

`k` ∈ {`raw`, `processed`}. Las fuentes de datos (`data.*`) no necesitan bloques `moved`.

### 3. Integration Points
- **Lambda raw ↔ Secrets Manager:** se añaden las variables de entorno `SALESFORCE_SECRET_ARN = var.salesforce_secret_arn`. `raw.py` lee `os.environ["SALESFORCE_SECRET_ARN"]` (`get_secret_value` acepta un ARN) y la región de `AWS_REGION`, que Lambda define automáticamente. Así el permiso IAM y el código siempre apuntan al mismo secreto. Requiere una imagen nueva (`v2`).
- **S3 → Lambda processed** y **EventBridge → Lambda raw:** mismo comportamiento que hoy. Se cablean en `envs/<env>/main.tf` con los outputs de los módulos. `aws_cloudwatch_event_rule.state = var.enable_schedule ? "ENABLED" : "DISABLED"`.
- **Backend:** `envs/<env>/backend.tf` con `bucket`, `key`, `region`, `encrypt = true` y `use_lockfile = true`. El nombre del bucket de state se escribe literal, porque el backend no admite variables, y sale del output de `bootstrap/`.

### 4. Files Changes

Nuevos:
- `terraform/bootstrap/terraform.tf`, `providers.tf`, `main.tf`, `variables.tf`, `outputs.tf`
- `terraform/modules/data_lake/main.tf`, `variables.tf`, `outputs.tf`, `terraform.tf`
- `terraform/modules/container_lambda/main.tf`, `iam.tf`, `variables.tf`, `outputs.tf`, `terraform.tf`
- `terraform/envs/dev/terraform.tf`, `backend.tf`, `providers.tf`, `main.tf`, `eventbridge.tf`, `variables.tf`, `outputs.tf`, `moved.tf`, `terraform.tfvars.example`, `.terraform.lock.hcl` (generado)
- `terraform/envs/prod/` con los mismos archivos que `dev`, **sin** `moved.tf` y con su propia clave de backend
- `terraform/README.md`: orden de despliegue (bootstrap → env), cómo publicar imágenes y cómo crear un entorno nuevo con `-target` a ECR

Modificados:
- `scripts/script1/raw.py`: leer el ARN del secreto y la región desde variables de entorno (líneas 34-45 y 154)

Eliminados (después de una migración verificada):
- `terraform/s3.tf`, `ecr.tf`, `iam.tf`, `lambda.tf`, `eventbridge.tf`, `variables.tf`, `terraform.tfvars.example`, `.terraform.lock.hcl` (de la raíz antigua)
- `terraform/src/`, `terraform/builds/`, `terraform/.terraform/`
- `terraform/terraform.tfstate*`: se conservan como respaldo **fuera del repo** hasta confirmar la migración, y luego se borran

## Implementation Plan

1. **Fase 0: respaldo y preparación**
   - Copiar `terraform/terraform.tfstate` y `.backup` a una carpeta de respaldo fuera del repo.
   - Comprobar que `terraform plan` en la raíz actual da **No changes**, para partir de un estado limpio.

2. **Fase 1: bootstrap del state remoto**
   - Escribir `bootstrap/` (bucket `pipeline-salesforce-tfstate-523859314548`, versionado, cifrado, bloqueo de acceso público y `prevent_destroy`).
   - Ejecutar `terraform init` y `terraform apply` en `bootstrap/` y anotar el nombre del bucket desde el output.

3. **Fase 2: módulos y entorno dev**
   - Escribir `modules/data_lake` y `modules/container_lambda` reproduciendo **exactamente** los argumentos actuales: nombres, `force_destroy`, reglas de ciclo de vida, timeouts, memoria y políticas IAM.
   - Escribir `envs/dev` con `terraform.tf` (`required_version = ">= 1.10, < 2.0"`, `aws ~> 6.0`), `providers.tf`, `variables.tf`, `outputs.tf`, el cableado y `moved.tf`.
   - Correr `terraform fmt -recursive` y `terraform validate`.

4. **Fase 3: migración del state (sin cambios funcionales)**
   - En esta fase, mantener temporalmente `image_tag = "v1"`, `MUTABLE`, la retención actual y el nombre actual de la regla de EventBridge, para aislar la migración.
   - Copiar el state a `envs/dev/`, ejecutar `terraform init -migrate-state` y confirmar la copia al backend S3.
   - `terraform plan`: el **único** cambio aceptable es la destrucción de los 4 recursos huérfanos (`lambda_exec`, `lambda_custom` y 2 attachments). Si aparece cualquier otro *create/destroy*, falta un bloque `moved` o un argumento difiere: corregirlo antes de aplicar.
   - `terraform apply`.

5. **Fase 4: correcciones de la Propuesta 1 (sin tags)**
   - Cambiar `raw.py`, construir y subir la imagen `v2` de **las dos** Lambdas: la etiqueta es compartida, así que también se publica `processed:v2` aunque `processed.py` no cambie. Las etiquetas ya publicadas no se tocan.
   - Activar `IMMUTABLE`, `image_tag = "v2"`, `log_retention_days = 14`, la variable `SALESFORCE_SECRET_ARN`, el sufijo `-dev` en EventBridge y `enable_schedule`.
   - `terraform plan`: actualizaciones in-place en ECR (×2), los log groups (×2) y las Lambdas (×2), y el reemplazo de la regla de EventBridge, su target y su permiso. Después, `apply`.

6. **Fase 5: limpieza y entorno prod**
   - Borrar los archivos de la raíz antigua y los restos sin uso.
   - Crear `envs/prod` y comprobar que `terraform init -backend=false` y `terraform validate` funcionan. No se inicializa contra el backend ni se aplica.
   - Escribir `terraform/README.md`.

## Testing Strategy

### Integration Tests
- `terraform fmt -check -recursive` y `terraform validate` en `bootstrap/`, `envs/dev` y `envs/prod`.
- Fase 3: `terraform state list` antes y después; deben aparecer las mismas direcciones mapeadas según la tabla, menos los 4 huérfanos. El plan no debe tocar buckets, Lambdas ni roles.
- Fase 4, prueba de punta a punta: invocar `salesforce-raw-dev` a mano (`aws lambda invoke`), comprobar que aparece el archivo en el bucket raw, que se genera el archivo homólogo en processed y que no hay errores en CloudWatch.
- Bloqueo: lanzar un `terraform plan` en dos terminales a la vez; la segunda debe fallar con un error de bloqueo.
- Opcional: `tflint` y `checkov -d terraform/`.

## Observability

### Logging
- Retención de 14 días en `/aws/lambda/salesforce-raw-<env>` y `/aws/lambda/salesforce-processed-<env>`, configurable con `log_retention_days`.

## Future Considerations

### Potential Enhancements
- Capa `curated` (añadir `"curated"` a `layers`) y una Lambda de scoring con `container_lambda` para los reportes con insights (README §2026-12-01).
- Tags comunes con `default_tags`, que quedaron fuera de este cambio a petición del usuario.
- CI con GitHub Actions: `fmt -check`, `validate`, `tflint` y `plan` en los PR.

### Known Limitations
- El state de `bootstrap/` es local. Si se pierde, se puede recuperar con `terraform import` del bucket.
- Los nombres de los buckets (`mi-salesforce-*`) se mantienen por compatibilidad, aunque no sigan un prefijo de proyecto.
- Para crear un entorno nuevo hace falta un primer `apply -target` a ECR y subir la imagen antes de crear la Lambda.

## Dependencies

### Development Dependencies
- Terraform >= 1.10 (instalado: 1.16.6), AWS CLI con credenciales con permisos sobre S3, IAM, ECR, Lambda, EventBridge y CloudWatch Logs, y Docker con el `credHelper` `ecr-login` ya configurado.

## Security Considerations
- El bucket de state tiene versionado, cifrado, bloqueo de acceso público y `prevent_destroy`. El state contiene ARNs y configuración, no secretos: las credenciales de Salesforce siguen en Secrets Manager.
- Se elimina el rol huérfano con permisos amplios. Cada Lambda queda con su política mínima.
- Cada entorno usa su propio secreto (`salesforce_secret_arn` por `tfvars`). `prod` no reutiliza credenciales de `dev`.

## Rollout Strategy
1. Respaldo del state local (Fase 0).
2. Bootstrap (Fase 1) → migración sin cambios funcionales (Fases 2-3) → verificación de punta a punta.
3. Correcciones (Fase 4) → verificación de punta a punta.
4. Limpieza y `prod` sin aplicar (Fase 5).
- **Rollback de la Fase 3:** restaurar el respaldo con `terraform state push` en la raíz antigua, o volver a la raíz `terraform/` original, que no se borra hasta la Fase 5.

## References
- [research/2026-12-20-panorama-del-proyecto.md](../research/2026-12-20-panorama-del-proyecto.md)
- Skill `terraform-style-guide` (HashiCorp Terraform Style Guide)
- Terraform: bloques `moved`, backend `s3` con `use_lockfile`, `terraform init -migrate-state`
