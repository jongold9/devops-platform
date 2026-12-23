# devops-platform

One small service taken all the way from code to a monitored Kubernetes deployment.

```
Terraform ──► EC2 on AWS ──► Ansible ──► k3s ──► Helm ──► demo-app
                                                   └────► Prometheus + Grafana
GitHub Actions: lint → test → deploy to kind → scan image → push to GHCR
```

| Path | What it does |
|---|---|
| `app/` | Flask service with Prometheus metrics, non-root image |
| `terraform/` | VPC, security group, EC2 node, S3 remote state, GitHub OIDC role |
| `ansible/` | SSH hardening, automatic security updates, pinned k3s |
| `helm/demo-app/` | Deployment, HPA, PDB, Ingress, ServiceMonitor, alerts, dashboard |
| `monitoring/` | kube-prometheus-stack values, alert unit tests |

## Run locally

Needs Docker (about 4 GB of RAM), kind, kubectl and Helm. No cloud account.

```bash
make up        # kind cluster + monitoring + app + smoke test
make grafana   # prints the login, then opens http://localhost:3000
make down
```

`make test` runs every static check. It also needs Terraform, promtool, ansible-lint and `app/requirements-dev.txt`.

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

# 4. Monitoring and the application
cd ..
export KUBECONFIG=$PWD/kubeconfig
helm upgrade --install monitoring kube-prometheus-stack \
  --repo https://prometheus-community.github.io/helm-charts --version 96.9.4 \
  -n monitoring --create-namespace -f monitoring/values.yaml --wait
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
- **Alerts have unit tests.** `promtool` checks that they fire, and that losing one of two pods does not page anyone.
- **Actions are pinned to commit SHAs,** because tags can be moved.

## Known limits

- No TLS yet. Next step: cert-manager with Let's Encrypt.
- Alertmanager has no receiver, so alerts are visible only in its UI.
- Deployment to AWS is manual. Next step: Argo CD.
