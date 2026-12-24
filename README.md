# devops-platform

One small service taken all the way from code to a monitored Kubernetes deployment.

```
Terraform ──► EC2 on AWS ──► Ansible ──► k3s ──► Helm ──► demo-app
                                                   ├────► Prometheus (metrics) ──┐
                                                   └────► Alloy ► Loki (logs) ───┴► Grafana
GitHub Actions: lint → test → deploy to kind → attack it → scan image → push to GHCR → sign
```

| Path | What it does |
|---|---|
| `app/` | Flask service with Prometheus metrics, non-root image |
| `terraform/` | VPC, security group, EC2 node, S3 remote state, GitHub OIDC role |
| `ansible/` | SSH hardening, automatic security updates, pinned k3s |
| `helm/demo-app/` | Deployment, HPA, PDB, Ingress, NetworkPolicy, ServiceMonitor, alerts, dashboard |
| `monitoring/` | Prometheus, Grafana, Loki and Alloy values, alert unit tests |
| `security/` | Policy that admits only images signed by CI, a namespace that rejects root |

## Run locally

Needs Docker (about 4 GB of RAM), kind, kubectl and Helm. No cloud account.

```bash
make up        # kind cluster + metrics + logs + app + smoke test
make grafana   # prints the login, then opens http://localhost:3000
make down
```

`make security` creates the same kind cluster if needed, installs Kyverno and attacks it (see below).
`make test` runs every static check. It also needs Terraform, promtool, ansible-lint and `app/requirements-dev.txt`.

## Security, tested by attacks

`make security` runs the image that CI signed, then tries to break the rules. CI does the same on every pull request. An attack counts as stopped only if it fails for the expected reason, and legitimate requests must keep working.

| Attack | Stopped by |
|---|---|
| An unsigned image from this very repository | Signature policy (Kyverno) |
| An image signed by the CI of another repository, or a public one | Signature policy |
| An unsigned image hidden in an init or debug container | Signature policy |
| A pod that may run as root | Pod Security, built into Kubernetes |
| Another namespace opening the application or its metrics | NetworkPolicy |
| The application connecting to another pod | NetworkPolicy |

Check an image yourself; its component list is signed as well, per architecture:

```bash
gh attestation verify oci://ghcr.io/jongold9/devops-platform:<commit-sha> --repo jongold9/devops-platform
```

## Deploy to AWS

This creates paid resources: a `t3.medium`, a 30 GB disk and a public IP.

```bash
# 1. Once: state bucket and the read-only CI role
cd terraform/bootstrap
terraform init
terraform apply -var state_bucket=<unique-name> -var github_subject=repo:<owner>/<repo>:pull_request

# 2. Infrastructure
cd ..
cp terraform.tfvars.example terraform.tfvars   # set your IP and SSH key
terraform init -backend-config="bucket=<unique-name>"
terraform apply
terraform output -raw ansible_inventory > ../ansible/inventory.ini

# 3. Kubernetes; writes ./kubeconfig
cd ../ansible
ansible-playbook site.yml

# 4. Monitoring, logging and the application
cd ..
export KUBECONFIG=$PWD/kubeconfig
make monitoring logging HELM=helm   # the cluster from KUBECONFIG instead of kind
helm upgrade --install demo-app helm/demo-app -n demo --create-namespace \
  --set image.tag=<commit-sha> --set monitoring.enabled=true \
  --set autoscaling.enabled=true --set ingress.enabled=true --set ingress.host=<your-domain>
```

The GHCR package must be public, or the cluster needs an image pull secret.
Remove everything except the bootstrap resources with `terraform destroy`.

To get `terraform plan` on pull requests, set these repository variables:
`AWS_ROLE_ARN`, `TF_STATE_BUCKET`, `ADMIN_CIDR`, `SSH_PUBLIC_KEY`.

## Design decisions

- **k3s on EC2, not EKS.** The EKS control plane costs more than this whole node. The trade-off: one node, no high availability.
- **No AWS keys in GitHub.** CI gets short-lived credentials through OIDC, and its role can read only the state, the AMI ID and EC2 metadata. Apply is manual.
- **SSH and the Kubernetes API are never public.** Terraform rejects a `/0` admin CIDR, and a test covers it.
- **Metrics use a separate port,** so the Ingress does not expose them.
- **Loki, not ELK.** Logs sit next to metrics in the same Grafana and need far less memory than Elasticsearch. The trade-off: no full-text index, so searches over large volumes are slower.
- **Alloy reads logs through the Kubernetes API.** It needs no root and no access to the node's disk. With many nodes, a DaemonSet that reads log files would put less load on the API.
- **Signatures without keys.** CI signs with its short-lived GitHub identity, so there is no private key to leak. The policy accepts only the CI workflow on `main`.
- **No signature check, no new pod.** If Kyverno or the registry is down, pods in a protected namespace do not start. Production needs at least two Kyverno replicas.
- **Alerts have unit tests.** `promtool` checks that they fire, and that losing one of two pods does not page anyone.
- **Actions are pinned to commit SHAs,** because tags can be moved.

## Known limits

- Only namespaces labelled `image-policy=signed` are protected. The steps above for AWS and `make up` do not install Kyverno.
- No TLS yet. Next step: cert-manager with Let's Encrypt.
- Alertmanager has no receiver, so alerts are visible only in its UI.
- Loki has no authentication and stores logs on one local disk for 7 days. Production would use object storage.
- Deployment to AWS is manual. [gitops-argocd](https://github.com/jongold9/gitops-argocd) shows the same chart delivered by Argo CD.
