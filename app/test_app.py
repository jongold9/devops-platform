import json

from prometheus_client import REGISTRY

from app import app

client = app.test_client()


def requests_total(route, status):
    labels = {"method": "GET", "route": route, "status": status}
    return REGISTRY.get_sample_value("http_requests_total", labels) or 0


def test_index_reports_service():
    response = client.get("/")
    assert response.status_code == 200
    assert response.json["service"] == "demo-app"


def test_healthz():
    assert client.get("/healthz").json == {"status": "ok"}


def test_unknown_paths_share_one_metric_series():
    before = requests_total("unmatched", "404")
    client.get("/random-1")
    client.get("/random-2")
    assert requests_total("unmatched", "404") == before + 2


def test_requests_are_logged_as_json(caplog):
    client.get('/a"b')
    client.get("/healthz")
    assert len(caplog.records) == 1
    entry = json.loads(caplog.records[0].message)
    assert entry["path"] == '/a"b'
    assert entry["status"] == 404
