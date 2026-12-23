FROM python:3.14-slim

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
WORKDIR /app

COPY requirements.txt .
# pip is not needed at runtime and brings its own CVEs.
RUN pip install --no-cache-dir -r requirements.txt && pip uninstall -y pip

COPY . .

ARG APP_VERSION=dev
ENV APP_VERSION=$APP_VERSION

USER 10001:10001
EXPOSE 8000 9000
CMD ["gunicorn", "app:app"]
