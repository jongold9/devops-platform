import json
import logging
import os
import socket
import sys
import time

from flask import Flask, g, jsonify, request
from prometheus_client import Counter, Histogram

REQUESTS = Counter(
    "http_requests_total", "HTTP requests", ["method", "route", "status"]
)
LATENCY = Histogram("http_request_duration_seconds", "HTTP request latency", ["route"])

access_log = logging.getLogger("access")
access_log.setLevel(logging.INFO)
access_log.addHandler(logging.StreamHandler(sys.stdout))

app = Flask(__name__)


@app.before_request
def start_timer():
    g.start = time.perf_counter()


@app.after_request
def record_request(response):
    # Label by route pattern, not raw path: random URLs must not create new series.
    route = request.url_rule.rule if request.url_rule else "unmatched"
    REQUESTS.labels(request.method, route, response.status_code).inc()
    duration = time.perf_counter() - g.start
    LATENCY.labels(route).observe(duration)
    # Probes run every few seconds and would bury real requests.
    if route != "/healthz":
        access_log.info(
            json.dumps(
                {
                    "level": "error" if response.status_code >= 500 else "info",
                    "method": request.method,
                    "path": request.path,
                    "route": route,
                    "status": response.status_code,
                    "duration_ms": round(duration * 1000, 1),
                }
            )
        )
    return response


@app.get("/")
def index():
    return jsonify(
        service="demo-app",
        version=os.getenv("APP_VERSION", "dev"),
        host=socket.gethostname(),
    )


@app.get("/healthz")
def healthz():
    return jsonify(status="ok")
