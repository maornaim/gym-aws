FROM python:3.12-slim

WORKDIR /app

COPY app/requirements.txt .

RUN pip install --no-cache-dir -r requirements.txt

# Readable by the non-root user, whatever the file permissions are on the building computer.
COPY --chmod=755 app/ .

USER 10001

EXPOSE 5000

# One worker, because each worker would need its own metrics port.
CMD ["gunicorn", "--workers", "1", "--threads", "4", "--bind", "0.0.0.0:5000", "app:app"]
