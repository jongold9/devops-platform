from prometheus_client import start_http_server

bind = "0.0.0.0:8000"
# One worker keeps Prometheus counters in a single process; scale with replicas instead.
workers = 1
threads = 8
worker_tmp_dir = "/dev/shm"
# No accesslog: the app writes its own, as JSON.


def post_worker_init(worker):
    # Separate port, so the Ingress never exposes metrics.
    start_http_server(9000)
