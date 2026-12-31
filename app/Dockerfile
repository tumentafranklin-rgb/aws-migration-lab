FROM python:3.13-slim
WORKDIR /app
COPY requirements.txt .
# The finished app does not need pip, and its bundled libraries had known problems.
RUN pip install --no-cache-dir -r requirements.txt && pip uninstall -y pip
COPY main.py page.html ./
LABEL org.opencontainers.image.source=https://github.com/tumentafranklin-rgb/aws-migration-lab
USER 10001
CMD ["gunicorn", "--bind", "0.0.0.0:8000", "--workers", "2", "--no-control-socket", "main:app"]
