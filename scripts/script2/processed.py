# =====================================================================
# processed.py  -  PASO 2 DEL PIPELINE: LIMPIAR
#
# Que hace este script, en una frase:
#   Cuando llega un archivo nuevo al bucket "raw", esta funcion lo lee,
#   le hace una limpieza ligera y guarda el resultado en el bucket
#   "processed". El archivo original en raw NO se toca ni se borra.
#
# Quien lo activa:
#   No lo ejecutas tu a mano. S3 avisa a la Lambda cada vez que se crea
#   un archivo .json en raw, y le entrega un "evento" que dice cual es.
# =====================================================================

# ---------------------------------------------------------------------
# IMPORTS
# ---------------------------------------------------------------------
import json                              # convierte entre texto JSON y diccionarios de Python
import logging                           # para escribir mensajes que se ven en CloudWatch
import os                                # para leer variables de entorno
from urllib.parse import unquote_plus    # para descodificar la ruta que entrega S3

import boto3                             # libreria para hablar con AWS

# Configuracion de los mensajes (logs): en Lambda, lo que escribas con
# logger.info aparece en CloudWatch, y asi puedes ver que paso en cada ejecucion.
logger = logging.getLogger()
logger.setLevel(logging.INFO)

# Cliente de S3: la linea de comunicacion con el servicio de almacenamiento.
# Se crea FUERA de la funcion para reutilizarlo entre ejecuciones (es mas rapido).
s3 = boto3.client("s3")

# Nombre del bucket de destino. Lo lee de una variable de entorno que pone
# Terraform, asi el nombre no queda escrito en el codigo.
# Si la variable no existe, la Lambda falla al arrancar con un KeyError.
processed_bucket = os.environ["PROCESSED_BUCKET_NAME"]


# ---------------------------------------------------------------------
# LA LIMPIEZA
# Aqui va lo que quieras cambiar en los datos. Por ahora hace una sola cosa.
# ---------------------------------------------------------------------
def clean(documento):
    #Limpieza ligera. Por ahora solo quita el campo tecnico 'attributes'."""

    # documento["data"] es la lista de cuentas. Recorremos una por una.
    for registro in documento["data"]:
        # pop quita la llave "attributes" (un dato tecnico de Salesforce
        # que no sirve para analizar). El None evita un error si no existe.
        registro.pop("attributes", None)

    # Devolvemos el documento ya limpio. La metadata no se toca.
    return documento


# ---------------------------------------------------------------------
# EL PUNTO DE ENTRADA
# Lambda ejecuta ESTA funcion cuando algo la activa. Recibe:
#   event   = la informacion de lo que paso (aqui: que archivo llego a S3)
#   context = datos tecnicos de la ejecucion (no lo usamos)
# ---------------------------------------------------------------------
def lambda_handler(event, context):

    # El evento trae una lista "Records". Normalmente tiene un solo archivo,
    # pero puede traer varios, por eso recorremos la lista.
    for record in event["Records"]:

        # De cada registro sacamos en que bucket esta el archivo y cual es su ruta.
        bucket = record["s3"]["bucket"]["name"]

        # S3 entrega la ruta "codificada": los caracteres especiales cambian
        # (por ejemplo "year=2026" llega como "year%3D2026").
        # unquote_plus la devuelve a su forma normal; sin esto no encontrariamos el archivo.
        key = unquote_plus(record["s3"]["object"]["key"])

        # PASO 1: LEER el archivo del bucket raw.
        # get_object lo descarga; ["Body"].read() obtiene su contenido en bytes.
        body = s3.get_object(Bucket=bucket, Key=key)["Body"].read()

        # json.loads convierte ese contenido en un diccionario de Python.
        documento = json.loads(body)

        # PASO 2: LIMPIAR, usando la funcion de arriba.
        documento = clean(documento)

        # PASO 3: GUARDAR en el bucket processed, con la misma ruta que tenia en raw.
        # json.dumps convierte el diccionario de vuelta a texto JSON,
        # y .encode lo pasa a bytes, que es lo que S3 recibe.
        s3.put_object(
            Bucket=processed_bucket,
            Key=key,
            Body=json.dumps(documento, ensure_ascii=False).encode("utf-8"),
            ContentType="application/json",
        )

        # Mensaje de control: aparece en CloudWatch, util para saber que archivo se proceso.
        logger.info(f"Procesado s3://{bucket}/{key} -> s3://{processed_bucket}/{key}")

    # Respuesta final de la funcion. Lambda la guarda como resultado de la ejecucion.
    return {
        "statusCode": 200,
        "body": "File processed successfully",
    }
