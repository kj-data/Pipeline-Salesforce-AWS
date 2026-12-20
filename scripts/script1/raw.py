# =====================================================================
# raw.py  -  PASO 1 DEL PIPELINE: EXTRAER
#
# Que hace este script, en una frase:
#   Entra a Salesforce, trae todas las cuentas (Account) y las guarda,
#   tal como llegan, en el bucket "raw" de S3 junto con una etiqueta
#   (metadata) que dice cuando y de donde salieron.
#
# Los pasos, en orden:
#   1. Leer las credenciales de Salesforce desde AWS Secrets Manager
#   2. Conectarse a Salesforce con esas credenciales
#   3. Pedirle las cuentas con una consulta SOQL
#   4. Envolver los datos con la metadata (el "contrato de datos")
#   5. Guardar el archivo JSON en el bucket raw de S3
# =====================================================================

# ---------------------------------------------------------------------
# IMPORTS: son las "herramientas" que este script necesita
# ---------------------------------------------------------------------

import json                                      # convierte entre texto JSON y diccionarios de Python
import boto3                                     # libreria para hablar con AWS (Secrets Manager, S3)
from botocore.exceptions import ClientError      # tipo de error que lanza AWS cuando algo falla
from simple_salesforce import Salesforce         # libreria para hablar con Salesforce
import os                                        # sirve para leer variables de entorno
from datetime import datetime, timezone          # para obtener la fecha y hora actual


# ---------------------------------------------------------------------
# PASO 1: LEER EL SECRETO
# Las credenciales de Salesforce NO estan escritas en el codigo: viven en
# AWS Secrets Manager. Esta funcion va a buscarlas y las devuelve.
# ---------------------------------------------------------------------
def get_secret():

    # Terraform le pasa a la Lambda el ARN del secreto (variable SALESFORCE_SECRET_ARN),
    # asi el codigo y el permiso IAM siempre apuntan al MISMO secreto.
    # get_secret_value acepta tanto el nombre como el ARN.
    secret_name = os.environ["SALESFORCE_SECRET_ARN"]
    # AWS_REGION la define Lambda automaticamente: es la region donde corre la funcion.
    region_name = os.environ["AWS_REGION"]

    # Creamos un "cliente": es como abrir una linea de comunicacion
    # con el servicio Secrets Manager de AWS.
    session = boto3.session.Session()
    client = session.client(
        service_name='secretsmanager',
        region_name=region_name
    )

    # Le pedimos el secreto. Si algo falla (no existe, no hay permiso...),
    # AWS lanza un ClientError y lo dejamos "subir" para ver el mensaje real.
    try:
        get_secret_value_response = client.get_secret_value(
            SecretId=secret_name
        )
    except ClientError as e:
        raise e

    # El secreto llega como texto. json.loads lo convierte en un diccionario
    # de Python, para poder usarlo asi: credenciales["client_id"]
    secret = get_secret_value_response['SecretString']
    credenciales = json.loads(secret)
    return(credenciales)


# ---------------------------------------------------------------------
# LA FUNCION DE ENTRADA
# Lo que esta ARRIBA (imports y get_secret) se carga una sola vez.
# Lo que esta DENTRO de lambda_handler se ejecuta CADA VEZ que algo
# (por ejemplo EventBridge a una hora fija) activa la Lambda.
# Por eso todo el trabajo del script va aqui adentro.
# ---------------------------------------------------------------------
def lambda_handler(event, context):

    # Ejecutamos la funcion y guardamos el resultado en la variable "credenciales".
    credenciales = get_secret()

    # Imprimimos SOLO los nombres de las llaves, no los valores.
    # Asi compruebas que el secreto se leyo bien sin exponer ninguna clave.
    print(credenciales.keys())


    # -----------------------------------------------------------------
    # PASO 2: CONECTARSE A SALESFORCE
    # -----------------------------------------------------------------

    # La libreria simple-salesforce arma sola la direccion
    #   https://<dominio>.salesforce.com
    # Por eso al "instance_url" le quitamos el "https://" y el ".salesforce.com":
    # si los dejaramos, la direccion quedaria duplicada y fallaria.
    dominio = (
        credenciales["instance_url"]
        .replace("https://", "")
        .replace(".salesforce.com", "")
        .rstrip("/")                         # quita una "/" final si la hubiera
    )

    # Iniciamos sesion con client_id y client_secret (el flujo OAuth).
    # "sf" es el objeto que usaremos para hacer preguntas a Salesforce.
    sf = Salesforce(
        consumer_key=credenciales["client_id"],
        consumer_secret=credenciales["client_secret"],
        domain=dominio
    )


    # -----------------------------------------------------------------
    # PASO 3: LA CONSULTA
    # SOQL es el "SQL" de Salesforce. Pedimos 8 campos de todas las cuentas.
    # -----------------------------------------------------------------
    CONSULTA = (
        "SELECT Id, Name, Type, Industry, BillingCity, BillingCountry, "
        "CreatedDate, SystemModstamp FROM Account"
    )

    # query_all trae TODOS los registros. (query a secas devuelve maximo
    # 2000 por pagina; query_all se encarga de pedir las paginas que falten.)
    # ["records"] se queda solo con la lista de cuentas, sin datos de control.
    registros = sf.query_all(CONSULTA)["records"]


    # -----------------------------------------------------------------
    # PASO 4: EL CONTRATO DE DATOS
    # Los datos NO se modifican. Solo los envolvemos con una "etiqueta"
    # (metadata) para saber de donde vienen y cuando se extrajeron.
    # -----------------------------------------------------------------

    # Fecha y hora actual en UTC (hora universal, no la de Colombia).
    now = datetime.now(timezone.utc)

    documento = {
        "metadata": {
            "source": "salesforce/Account",                          # de donde salen los datos
            "ingested_at_utc": now.isoformat(timespec="seconds"),    # cuando se extrajeron
            "record_count": len(registros),                          # cuantas cuentas hay (para verificar)
            "run_id": now.strftime("%Y%m%dT%H%M%SZ"),                # identificador de esta ejecucion
        },
        "data": registros,  # las cuentas originales, sin modificar
    }


    # -----------------------------------------------------------------
    # PASO 5: GUARDAR EN S3
    # -----------------------------------------------------------------

    # La "ruta" es el nombre completo del archivo dentro del bucket.
    # Las barras hacen que S3 lo muestre como carpetas, organizadas por fecha.
    # Ejemplo: salesforce/account/year=2026/month=11/day=15/account_143012.json
    # (No empieza con "raw/" porque el bucket ya se llama raw.)
    ruta = (
        f"salesforce/account/"
        f"year={now:%Y}/month={now:%m}/day={now:%d}/"
        f"account_{now:%H%M%S}.json"
    )

    # Cliente de S3: la linea de comunicacion con el servicio de almacenamiento.
    # Sin region_name: boto3 usa AWS_REGION, la region donde corre la Lambda.
    s3 = boto3.client("s3")

    # Subimos el archivo:
    #   Bucket = en que bucket va (su nombre viene de la variable de entorno RAW_BUCKET_NAME,
    #            que Terraform le pasa a la Lambda; asi el nombre no queda escrito en el codigo)
    #   Key    = la ruta del archivo dentro del bucket
    #   Body   = el contenido, convertido de diccionario a texto JSON y luego a bytes
    s3.put_object(
        Bucket=os.environ["RAW_BUCKET_NAME"],
        Key=ruta,
        Body=json.dumps(documento, ensure_ascii=False).encode("utf-8"),
        ContentType="application/json",
    )

    # Mensaje final de control, para ver en la terminal (o en los logs de CloudWatch).
    print(f"OK: {len(registros)} registros guardados en s3://{os.environ['RAW_BUCKET_NAME']}/{ruta}")