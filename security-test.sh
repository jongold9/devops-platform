#!/usr/bin/env bash
# Attacks the cluster and passes only if every attack is stopped for the expected reason.
# Each group starts with a legitimate request, so "everything is blocked" cannot pass.
set -euo pipefail
KUBECTL=${KUBECTL:-kubectl}
IMAGE=${IMAGE:?} SIGNED_TAG=${SIGNED_TAG:?}
# Published by this repository before it signed images: right name, no signature.
UNSIGNED=$IMAGE:976469bba0031294a7526507dbaada1d54ab4035
# Signed, but by the CI of another repository.
FOREIGN=ghcr.io/jongold9/nginx-min:latest

ok()   { echo "ok: $*"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

# pod <name> <image> [init image] [runAsNonRoot]
pod() {
  local init=''
  [ -z "${3:-}" ] || init="initContainers: [{name: init, image: '$3', securityContext: {allowPrivilegeEscalation: false, capabilities: {drop: [ALL]}}}]"
  cat <<YAML
apiVersion: v1
kind: Pod
metadata: {name: $1, namespace: secure}
spec:
  securityContext: {runAsNonRoot: ${4:-true}, runAsUser: 10001, seccompProfile: {type: RuntimeDefault}}
  $init
  containers: [{name: app, image: '$2', securityContext: {allowPrivilegeEscalation: false, capabilities: {drop: [ALL]}}}]
YAML
}

# rejected <description> <expected reason>, manifest on stdin
rejected() {
  local out
  if out=$($KUBECTL create -f - 2>&1); then fail "$1 was accepted"; fi
  [[ $out == *"$2"* ]] || fail "$1 was rejected for another reason: $out"
  ok "$1 is rejected"
}

# fetch <namespace> <pod> <url>: prints the body; exit 7 means that the connection timed out
fetch() {
  $KUBECTL -n "$1" exec "$2" -- python -c '
import sys, urllib.request
try:
    print(urllib.request.urlopen(sys.argv[1], timeout=5).read(300).decode())
except (TimeoutError, urllib.error.URLError) as e:
    if "timed out" in str(e): sys.exit(7)
    raise' "$3" 2>&1
}

# blocked <description> <fetch arguments>
blocked() {
  local what=$1 rc=0 out; shift
  out=$(fetch "$@") || rc=$?
  [ "$rc" = 7 ] || fail "$what: expected a timeout, got exit code $rc: $out"
  ok "$what is blocked"
}

echo "== Images"
$KUBECTL -n secure rollout status deploy/demo-app --timeout 3m >/dev/null
image=$($KUBECTL -n secure get pods -l app.kubernetes.io/name=demo-app -o jsonpath='{.items[0].spec.containers[0].image}')
[[ $image == *@sha256:* ]] || fail "the image is not pinned to a digest: $image"
ok "the signed image runs, pinned to its digest"

reason="must be signed by the CI"
pod unsigned "$UNSIGNED"                                 | rejected "an unsigned image from our own registry" "$reason"
pod foreign "$FOREIGN"                                   | rejected "an image signed by another repository" "$reason"
pod public docker.io/library/busybox:1.37                | rejected "a public image" "$reason"
pod hidden "$IMAGE:$SIGNED_TAG" "$UNSIGNED"              | rejected "an unsigned init container next to a signed image" "$reason"

if out=$($KUBECTL -n secure debug "$($KUBECTL -n secure get pods -o name | head -1)" --image="$UNSIGNED" --profile=restricted 2>&1); then
  fail "a debug container with an unsigned image was accepted"
fi
[[ $out == *"$reason"* ]] || fail "the debug container was rejected for another reason: $out"
ok "an unsigned debug container in a running pod is rejected"

echo "== Privileges"
pod root "$IMAGE:$SIGNED_TAG" "" false                   | rejected "a pod that may run as root" "violates PodSecurity"

echo "== Network"
for ns in monitoring outsider; do
  $KUBECTL create namespace $ns --dry-run=client -o yaml | $KUBECTL apply -f - >/dev/null
  $KUBECTL -n $ns run probe --image="$IMAGE:$SIGNED_TAG" --restart=Never >/dev/null
  $KUBECTL -n $ns wait --for=condition=Ready pod/probe --timeout=2m >/dev/null
done
app=demo-app.secure
probe=$($KUBECTL -n outsider get pod probe -o jsonpath='{.status.podIP}')
target=$($KUBECTL -n secure get pods -l app.kubernetes.io/name=demo-app -o jsonpath='{.items[0].metadata.name}')

fetch monitoring probe "http://$app:9000/metrics" >/dev/null || fail "monitoring cannot read the metrics"
ok "monitoring reads the metrics"
fetch monitoring probe "http://$probe:8000/healthz" >/dev/null || fail "the outside pod does not answer, so a blocked connection to it would prove nothing"
blocked "another namespace opening the application" outsider probe "http://$app/"
blocked "another namespace reading the metrics" outsider probe "http://$app:9000/metrics"
blocked "the application connecting to another pod" secure "$target" "http://$probe:8000/healthz"

echo "All attacks were stopped."
