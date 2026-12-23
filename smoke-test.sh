#!/usr/bin/env bash
# Checks the deployed stack end to end: app answers, Prometheus scrapes it, rules are loaded.
set -euo pipefail
KUBECTL=${KUBECTL:-kubectl}

get() { $KUBECTL get --raw "/api/v1/namespaces/$1/services/$2/proxy/$3"; }

retry() {
  for _ in $(seq 24); do
    if "$@" >/dev/null 2>&1; then return 0; fi
    sleep 5
  done
  echo "FAIL: $*" >&2
  return 1
}

# No grep -q here: it exits early, kubectl gets SIGPIPE and pipefail reports a failure.
prom=monitoring-kube-prometheus-prometheus:9090
app_answers()     { get demo demo-app:80 "" | grep '"service":"demo-app"'; }
target_is_up()    { get monitoring $prom 'api/v1/query?query=sum(up%7Bjob%3D%22demo-app%22%7D)' | grep '"2"\]'; }
rules_loaded()    { get monitoring $prom api/v1/rules | grep DemoAppDown; }
# LogQL: {app="demo-app"} | json | route="/"
logs_collected()  { get monitoring loki:3100 'loki/api/v1/query_range?query=%7Bapp%3D%22demo-app%22%7D%7Cjson%7Croute%3D%22%2F%22' | grep '"values"'; }
dashboard_found() { $KUBECTL -n demo get configmap demo-app-dashboard; }

for check in app_answers target_is_up rules_loaded logs_collected dashboard_found; do
  retry "$check"
  echo "ok: $check"
done
