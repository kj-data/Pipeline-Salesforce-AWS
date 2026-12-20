FROM public.ecr.aws/lambda/python:3.12
COPY processed.py ${LAMBDA_TASK_ROOT}/
CMD ["processed.lambda_handler"]