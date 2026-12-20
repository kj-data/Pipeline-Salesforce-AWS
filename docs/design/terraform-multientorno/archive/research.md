# Investigación: panorama completo de Pipeline-Salesforce-AWS

Fecha: 2026-12-20 · Rama: `main` (último commit `a62f2cb`) · Alcance: estructura, scripts, `src/`, `terraform/`, configuración y flujo de datos, tal como están hoy.

## Resumen

El proyecto tiene dos mitades. La primera es **local** y ya está en git: toma el dataset público *CRM Sales Opportunities* (Kaggle), lo transforma al formato de Salesforce en un notebook y lo carga en una org de Salesforce con scripts de `src/` (cargar, reparar cuentas fallidas y recortar oportunidades). Además, extrae `Account` de vuelta a una carpeta `raw/` local y la limpia hacia `processed/`. La segunda mitad es **en la nube**, todavía sin commit (`scripts/`, `terraform/`): dos Lambdas en contenedores Docker (ECR) replican el patrón raw → processed sobre dos buckets S3. Una Lambda extrae `Account` desde Salesforce con credenciales de Secrets Manager. La otra se dispara con eventos de S3 y limpia el archivo. Según el state, Terraform ya desplegó toda la infraestructura en `us-east-2`, pero la regla diaria de EventBridge está `DISABLED`. El README es una bitácora de avances y, además, describe un paso de *scoring* de oportunidades que todavía no existe en el código.

## 1. Estructura del repositorio

| Ruta | Estado en git | Contenido |
|---|---|---|
| `crm_kaggle_dataset.ipynb` | commit `31dff2a` | Descarga y transforma el dataset de Kaggle |
| `data/raw/`, `data/salesforce_ready/` | commit `31dff2a` | CSV originales y CSV listos para Salesforce |
| `src/` | commits `31dff2a`, `a62f2cb` | Scripts locales de carga, extracción y limpieza |
| `raw/`, `processed/`, `salesforce_extracts/` | en commit `a62f2cb`, **ignorados** desde entonces (`.gitignore:1349-1351`) | Salidas locales del pipeline |
| `scripts/script1`, `scripts/script2` | sin seguimiento | Código y Dockerfiles de las dos Lambdas |
| `terraform/` | sin seguimiento | Infraestructura AWS, state, módulos descargados, artefactos |
| `main.py` | borrado en el working tree | Era un "Hello world" de `uv init` |
| `.claude/skills`, `.agents/skills`, `skills-lock.json` | sin seguimiento | Skill `terraform-style-guide` (hashicorp/agent-skills) |

Configuración:
- `pyproject.toml:6` usa Python `>=3.13` (`.python-version` = `3.13`). Las dependencias están en `pyproject.toml:7-17`: boto3, pandas, pyarrow, simple-salesforce, python-dotenv, requests, faker, numpy. El grupo dev (`pyproject.toml:19-24`) tiene jupyter, ipykernel y kagglehub. Los cambios sin commit añaden `boto3` y `botocore[crt]`.
- `.vscode/settings.json:2` contiene `python.terminal.useEnvFile: true`, que carga el `.env` local (existe y está ignorado en `.gitignore:153`).
- Variables de entorno que usa el código local: `SF_DOMAIN`, `SF_CONSUMER_KEY`, `SF_CONSUMER_SECRET` (`src/load_to_salesforce.py:17-23`, `src/test_connection.py:7-9`).

## 2. Preparación del dataset (notebook)

`crm_kaggle_dataset.ipynb`:
- Celdas 0-3: descargan `innocentmfa/crm-sales-opportunities` con `kagglehub` y copian `accounts.csv` y `sales_pipeline.csv` a `data/raw/`.
- Celdas 4-6: exploran los datos (forma, duplicados, conteos por `sector`, `office_location`, `deal_stage` y nulos).
- Celda 7 (la transformación):
  - Cuentas → `Name, Industry, BillingCountry, AnnualRevenue (revenue×1e6), NumberOfEmployees`. Un comentario dice que **no se corrigen a propósito** `technolgy` ni `Philipines`, para que la limpieza los resuelva después.
  - Oportunidades → `Name = "<product> - <account | Sin cuenta>"`, `AccountName` temporal y `StageName` traducido (`Engaging→Qualification`, `Won→Closed Won`, `Lost→Closed Lost`). `CloseDate` usa hoy+90 días si falta, y `Description` guarda `opportunity_id`, `sales_agent` y `engage_date`.
  - Comprobaciones con `assert`: los nombres de cuenta son únicos, todas las etapas están traducidas y no hay cuentas inexistentes.
  - Escribe `data/salesforce_ready/accounts_sf.csv` (85 filas) y `opportunities_sf.csv` (8.800 filas).

## 3. Scripts locales (`src/`)

### Conexión y carga
- `src/test_connection.py:11-39`: hace OAuth `client_credentials` contra `https://{SF_DOMAIN}/services/oauth2/token` y consulta 5 cuentas por REST (`v60.0`).
- `src/load_to_salesforce.py`:
  - `connect()` (`:16-31`): mismo flujo OAuth, y crea `Salesforce(instance=..., session_id=...)`.
  - `to_records()` (`:34-46`): convierte un DataFrame en una lista de dicts, omite los NaN y convierte los tipos de numpy.
  - `report()` (`:49-60`): cuenta los éxitos y los errores, y escribe `errors_<label>.csv` en `data/salesforce_ready/`.
  - `main()` (`:63-97`): termina sin hacer nada si la org ya tiene cuentas u oportunidades. Si no, inserta cuentas por Bulk, mapea `AccountName → AccountId` e inserta oportunidades.
- `data/salesforce_ready/errors_account.csv`: 2 cuentas fallaron (`Bioholding`/`Philipines` y `Hottechi`/`Korea`) con `FIELD_INTEGRITY_EXCEPTION`, porque Salesforce no reconoce esos países de facturación.

### Mantenimiento de la org
- `src/fix_failed_accounts.py:6-45`: recrea las cuentas fallidas sin `BillingCountry` y guarda el país original en `Description`. Evita duplicados consultando primero las cuentas existentes. Después vincula las oportunidades con `AccountId = null` cuyo nombre termina en `" - <cuenta>"`.
- `src/trim_salesforce.py:7-52`: reduce las oportunidades a `TARGET = 1200`. Conserva 100 "Sin cuenta" y 40 de las cuentas fallidas, y reparte el resto proporcionalmente por `StageName` (`random_state=42`). Por defecto solo simula; con `--apply` borra, previa confirmación escribiendo `BORRAR`.
- `fix_failed_accounts.py` y `trim_salesforce.py` importan `connect` (y `DATA`, `to_records`) desde `load_to_salesforce`.

### Extracción y limpieza locales (antecesoras de las Lambdas)
- `src/extract_account.py`:
  - Ejecuta el **Salesforce CLI** (`sf data query ... --json`) contra el alias `my-org` (`:23-29`, `:46-65`), o lee un JSON ya exportado con `--desde-archivo` (`:68-72`).
  - `guardar_raw()` (`:75-100`) envuelve los registros en el "contrato de datos" `{metadata: {source, ingested_at_utc, record_count, run_id}, data: [...]}` y escribe `raw/salesforce/account/year=YYYY/month=MM/day=DD/account_HHMMSS.json`.
  - El docstring (`:5-8`) menciona `scripts/extraer_account.py`, pero el archivo está en `src/extract_account.py`.
- `src/process_account.py`:
  - `cargar_raw()` (`:36-55`) lee **todos** los `account_*.json` de `raw/` y añade `_run_id`, `_ingested_at_utc` y `_source_file`.
  - `limpiar()` (`:58-88`) elimina `attributes`, quita espacios sobrantes en el texto, normaliza `Industry` (minúsculas, corrige `technolgy` y lo pasa a Title Case), convierte fechas a UTC y deduplica por `Id`, conservando el registro más reciente.
  - `reporte_calidad()` (`:91-99`) muestra nulos y la distribución de `Industry`.
  - `guardar()` (`:102-115`) escribe `processed/salesforce/account/account_clean.csv` y `.parquet`.

## 4. Lambdas (`scripts/`)

### Lambda RAW: `scripts/script1/raw.py`
- `get_secret()` (`:34-60`) lee `prod/salesforce/oauth` de Secrets Manager en `us-east-2`. Las claves usadas son `instance_url`, `client_id` y `client_secret`.
- `lambda_handler()` (`:70-169`):
  - Extrae el dominio de `instance_url` quitando `https://` y `.salesforce.com`.
  - Se conecta con `Salesforce(consumer_key, consumer_secret, domain)`. Es un mecanismo de autenticación distinto al de `src/load_to_salesforce.py`.
  - Ejecuta `query_all` con la misma SOQL de 8 campos que `extract_account.py`.
  - Arma el mismo sobre `metadata`/`data`.
  - Escribe en `s3://$RAW_BUCKET_NAME/salesforce/account/year=…/month=…/day=…/account_HHMMSS.json`.
- `scripts/script1/Dockerfile`: imagen base `public.ecr.aws/lambda/python:3.12`, instala `simple_salesforce==1.12.10` (`requirements.txt`) y usa el handler `raw.lambda_handler`.

### Lambda PROCESSED: `scripts/script2/processed.py`
- `processed_bucket` sale de `PROCESSED_BUCKET_NAME` y se lee al cargar el módulo (`:36`).
- `clean()` (`:43-53`) **solo** elimina `attributes` de cada registro.
- `lambda_handler()` (`:62-103`) recorre `event["Records"]`, decodifica la key con `unquote_plus` y lee el archivo de raw. Lo limpia y lo escribe en el bucket processed con **la misma key**.
- `scripts/script2/Dockerfile`: imagen base `python:3.12` sin requirements (boto3 ya viene en la imagen), handler `processed.lambda_handler`.

## 5. Infraestructura (`terraform/`)

Proveedor y variables:
- `terraform/s3.tf:10-12`: el `provider "aws"` está declarado dentro de `s3.tf`, con `us-east-2`. No hay `versions.tf` ni `backend`, así que el state es local (`terraform.tfstate`, serial 99, Terraform 1.16.6).
- `terraform/variables.tf:1-10`: variables `environment` y `salesforce_secret_arn`, con valores en `terraform.tfvars`.
- `terraform/ecr.tf:12-16`: la variable `image_tag` (default `v1`) está declarada en `ecr.tf`.

Recursos:
- **S3** (`s3.tf:17-83`): `for_each` sobre `raw` y `processed`, con nombres `mi-salesforce-<capa>-<env>`. Tienen versionado, cifrado AES256, bloqueo de acceso público y una regla de ciclo de vida que borra las versiones no actuales a los 30 días y las subidas multiparte incompletas a los 7.
- **ECR** (`ecr.tf:18-54`): repositorios `salesforce-raw-<env>` y `salesforce-processed-<env>` con `scan_on_push`, `force_delete = true` y una política que conserva las 5 imágenes más recientes. El output `ecr_repository_urls` publica sus URLs.
- **IAM**:
  - `lambda.tf:24-93`: un rol por Lambda. `raw_exec` puede `GetSecretValue` y hacer `PutObject` en raw. `processed_exec` puede hacer `GetObject` en raw y `PutObject` en processed, sin acceso al secreto. Los dos tienen `AWSLambdaBasicExecutionRole`.
  - `iam.tf:1-52`: define también un rol compartido `lambda_exec` con la política `lambda_custom` (Get/Put en raw, Put en processed y el secreto). Está en el state, pero ningún módulo Lambda lo referencia. El documento `lambda_assume` (`iam.tf:1-9`) sí lo reutilizan los dos roles de `lambda.tf`.
- **Lambdas** (`lambda.tf:100-160`): módulo `terraform-aws-modules/lambda/aws` `8.7.0`, `package_type = "Image"`, `x86_64`, con roles externos (`create_role = false`).
  - `salesforce-raw-<env>`: timeout 300 s, 256 MB, variable `RAW_BUCKET_NAME`.
  - `salesforce-processed-<env>`: timeout 60 s, 256 MB, variable `PROCESSED_BUCKET_NAME`.
  - El comentario en `lambda.tf:12-15` documenta el orden de despliegue: crear ECR con `-target`, subir las imágenes y después hacer `apply` completo.
- **Disparadores**:
  - S3 → processed (`lambda.tf:167-185`): `s3:ObjectCreated:*` con sufijo `.json` sobre el bucket raw, más el permiso `allow_s3`.
  - EventBridge → raw (`eventbridge.tf:1-20`): `cron(0 6 * * ? *)` (06:00 UTC diario), con **`state = "DISABLED"`**, más el permiso `allow_eventbridge`.

Archivos auxiliares en `terraform/`:
- `src/main.py`: un handler placeholder (`print("placeholder")`), y `builds/<hash>.zip`.
- `.terraform/modules/modules.json`: registra un módulo `lambda_function` que ya no aparece en ningún `.tf` (restos de una versión anterior basada en zip).
- `account_220324.json`: una salida descargada del bucket raw (85 registros, `run_id 20261119T220324Z`, todavía con `Industry: "technolgy"`).
- `salida.json`: contiene `null` (respuesta de una invocación de Lambda).
- Según el state, están desplegados todos los recursos anteriores: ambos módulos Lambda con su log group, 2 buckets con su configuración, 2 repositorios ECR, los 3 roles y las 4 políticas.

## 6. Flujo de datos de punta a punta

```
Kaggle ──notebook──▶ data/raw/*.csv ──notebook──▶ data/salesforce_ready/*.csv
                                                        │
                           src/load_to_salesforce.py ───┘ (Bulk insert Account + Opportunity)
                           src/fix_failed_accounts.py      (2 cuentas con país inválido)
                           src/trim_salesforce.py          (8.800 → 1.200 oportunidades)
                                                        ▼
                                              ┌── Org de Salesforce ──┐
                    LOCAL                     │                       │            AWS (us-east-2)
  src/extract_account.py (sf CLI)  ◀──────────┘                       └──────────▶ Lambda salesforce-raw
        ▼                                                                    (EventBridge 06:00 UTC, DISABLED;
  raw/salesforce/account/year=…/…json                                         secreto prod/salesforce/oauth)
        ▼                                                                             ▼
  src/process_account.py                                         s3://mi-salesforce-raw-<env>/salesforce/account/year=…/…json
        ▼                                                                             ▼ (S3 ObjectCreated *.json)
  processed/salesforce/account/account_clean.{csv,parquet}                    Lambda salesforce-processed
                                                                                      ▼
                                                             s3://mi-salesforce-processed-<env>/<misma key>
```

Conexiones entre componentes:
- **Contrato de datos compartido**: `extract_account.py:80-88` y `raw.py:128-136` producen el mismo sobre `metadata`/`data` y la misma partición `year=/month=/day=`. `process_account.py` y `processed.py` consumen ese sobre.
- **Diferencia de limpieza**: la versión local (`process_account.py:58-88`) normaliza, convierte tipos, deduplica y escribe CSV/Parquet. La versión Lambda (`processed.py:43-53`) solo elimina `attributes` y escribe JSON.
- **Diferencia de autenticación**: los scripts locales usan OAuth `client_credentials` con `requests` y el `.env`, o el CLI `sf`. La Lambda usa `simple_salesforce` con `consumer_key`/`consumer_secret` desde Secrets Manager.
- **Versiones de Python**: proyecto local en 3.13 (`pyproject.toml:6`) e imágenes Lambda en 3.12 (Dockerfiles).
- **Objetos extraídos**: los dos pipelines extraen solo `Account`. Las `Opportunity` se cargan en Salesforce, pero ningún pipeline las extrae todavía.

## 7. Estado declarado en el README (bitácora)

`README.md` (cambios sin commit) registra, por fecha:
- Separación en dos buckets para evitar que la Lambda se dispare a sí misma (`:3`).
- Del 12 al 18 de noviembre de 2026: scripts raw/processed funcionando, Dockerización, login en ECR y configuración de `credHelpers` → `ecr-login` en `~/.docker/config.json` (`:5-23`).
- 19 de noviembre de 2026: idea de CI con GitHub Actions (`terraform fmt -check`, `validate`, linter). No hay ningún directorio `.github/` en el repo (`:25-26`).
- 1 de diciembre de 2026: descripción del dataset y de un caso de uso de **priorización de oportunidades abiertas**. Incluye un puntaje de 0 a 100 (historial de la cuenta 40, valor del producto 25, etapa 20, tamaño de la cuenta 15), una alerta de oportunidad estancada y una salida en `curated/follow_up/` con las 5 mejores por vendedor (`:29-89`). Nada de esto existe en el código: no hay prefijo `curated/` ni lógica de puntaje, y las tablas `products` y `sales_teams` no están en `data/raw/`.
