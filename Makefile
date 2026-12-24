CLUSTER       := devops-platform
IMAGE         := ghcr.io/jongold9/devops-platform
TAG           := local
STACK_VERSION := 96.9.4
LOKI_VERSION  := 22.6.0
ALLOY_VERSION := 1.17.0
KYVERNO_VERSION := 3.10.0
# An image that CI built and signed on main; a local build has no signature.
SIGNED_TAG    := 06fab317f7563088cf34c81c4beb077fd12f923f
# Always target the kind cluster, never whatever context is currently active.
KUBECTL       := kubectl --context kind-$(CLUSTER)
HELM          := helm --kube-context kind-$(CLUSTER)

.PHONY: up cluster image monitoring logging app smoke security grafana down test

up: cluster image monitoring logging app smoke ## Everything, locally, in kind

cluster:
	kind get clusters | grep -qx $(CLUSTER) || kind create cluster --name $(CLUSTER) --wait 2m

image:
	docker build --build-arg APP_VERSION=$(TAG) -t $(IMAGE):$(TAG) app
	kind load docker-image $(IMAGE):$(TAG) --name $(CLUSTER)

monitoring:
	$(HELM) upgrade --install monitoring kube-prometheus-stack \
		--repo https://prometheus-community.github.io/helm-charts --version $(STACK_VERSION) \
		--namespace monitoring --create-namespace -f monitoring/values.yaml --wait --timeout 10m

logging:
	$(HELM) upgrade --install loki loki \
		--repo https://grafana-community.github.io/helm-charts --version $(LOKI_VERSION) \
		--namespace monitoring --create-namespace -f monitoring/loki-values.yaml --wait --timeout 5m
	$(HELM) upgrade --install alloy alloy \
		--repo https://grafana.github.io/helm-charts --version $(ALLOY_VERSION) \
		--namespace monitoring -f monitoring/alloy-values.yaml --wait --timeout 5m

app:
	$(HELM) upgrade --install demo-app helm/demo-app --namespace demo --create-namespace \
		--set image.tag=$(TAG) --set monitoring.enabled=true --wait --timeout 3m
	# The local tag never changes, so restart to pick up a rebuilt image.
	$(KUBECTL) -n demo rollout restart deploy/demo-app
	$(KUBECTL) -n demo rollout status deploy/demo-app --timeout 2m

smoke:
	KUBECTL="$(KUBECTL)" ./smoke-test.sh

security: cluster ## Admit only signed images, then attack the cluster
	$(HELM) upgrade --install kyverno kyverno \
		--repo https://kyverno.github.io/kyverno --version $(KYVERNO_VERSION) \
		--namespace kyverno --create-namespace --wait --timeout 5m
	$(KUBECTL) apply -f security/namespace.yaml -f security/image-policy.yaml
	$(KUBECTL) wait imagevalidatingpolicies/signed-by-ci --timeout 2m \
		--for=jsonpath='{.status.conditionStatus.conditions[?(@.type=="WebhookConfigured")].status}'=True
	$(HELM) upgrade --install demo-app helm/demo-app --namespace secure \
		--set image.tag=$(SIGNED_TAG) --wait --timeout 5m
	KUBECTL="$(KUBECTL)" IMAGE=$(IMAGE) SIGNED_TAG=$(SIGNED_TAG) ./security-test.sh

grafana:
	@echo "http://localhost:3000  user: admin  password: $$($(KUBECTL) -n monitoring get secret monitoring-grafana -o jsonpath='{.data.admin-password}' | base64 -d)"
	$(KUBECTL) -n monitoring port-forward svc/monitoring-grafana 3000:80

down:
	kind delete cluster --name $(CLUSTER)

test:
	cd app && ruff check . && ruff format --check . && pytest -q
	terraform fmt -check -recursive terraform
	cd terraform && terraform init -backend=false -input=false >/dev/null && terraform validate && terraform test
	cd terraform/bootstrap && terraform init -backend=false -input=false >/dev/null && terraform validate
	cd ansible && ansible-lint
	helm lint --strict helm/demo-app
	promtool test rules monitoring/alerts.test.yaml
