# Platform v2: Production-Style DevOps Platform on AWS

A 30-day build-in-public project. Three FastAPI microservices go from local development to a production-style platform on AWS EKS, using Terraform, GitOps, DevSecOps and SRE practices.

> Follow-up to my first 30-day sprint: [Notes-API-Kubernetes](https://github.com/Raani1011/Notes-API-Kubernetes), where I deployed a single API on EKS with Terraform, GitHub Actions, Prometheus/Grafana and ArgoCD.

---

## Target Architecture

```mermaid
flowchart LR
    C[Client] --> ALB[AWS ALB + HTTPS]
    ALB --> US[users-service]
    ALB --> NS[notes-service]
    NS --> NF[notifications-service]
    US --> RDS[(Amazon RDS PostgreSQL)]
    NS --> RDS
    SM[AWS Secrets Manager] --> ESO[External Secrets Operator]
    ESO --> US
    ESO --> NS
    GIT[Git repo] --> ARGO[ArgoCD]
    ARGO --> US
    ARGO --> NS
    ARGO --> NF
```

- **users-service** handles registration and login, and issues JWT tokens
- **notes-service** verifies the JWT and manages each user's notes
- **notifications-service** receives events when notes change
- All three services are deployed by **ArgoCD** from Git. Database credentials come from **AWS Secrets Manager** through **External Secrets Operator**, so no secrets are stored in Git.

---

## Tech Stack

| Area | Tools |
|------|-------|
| Backend | Python, FastAPI, SQLAlchemy, PostgreSQL, JWT, bcrypt |
| Containers | Docker, Docker Compose |
| Orchestration | Kubernetes (minikube locally, AWS EKS in the cloud), Helm |
| Infrastructure as Code | Terraform (VPC, EKS, RDS) |
| GitOps | ArgoCD (app-of-apps), Argo Rollouts |
| CI/CD | GitLab CI |
| Security | Trivy, Checkov, cosign, Kyverno |
| Observability | Prometheus, Grafana, OpenTelemetry, Tempo |
| Scaling and Cost | Karpenter, spot instances, OpenCost |

---

## Roadmap

### Week 1: Build and AWS Foundation
- [x] Day 1: Repo setup, AWS budget alert, users-service (register, login, JWT, health)
- [x] Day 2: notes-service (JWT-protected CRUD)
- [x] Day 3: notifications-service + Docker Compose with PostgreSQL
- [x] Day 4: Terraform for VPC, EKS (spot nodes) and RDS
- [x] Day 5: Secrets Manager + External Secrets Operator
- [x] Day 6: Reusable Helm chart + ArgoCD app-of-apps
- [x] Day 7: Public ALB with path-based routing via AWS Load Balancer Controller (HTTPS + custom domain pending domain verification)

### Week 2: DevSecOps with GitLab CI
- [x] Day 8: Local minikube + ArgoCD, repo mirrored to GitLab
- [x] Day 9: GitLab CI build, test and push
- [x] Day 10: Trivy image scanning
- [x] Day 11: Checkov Terraform scanning
- [x] Day 12: cosign image signing
- [x] Day 13: Kyverno policies
- [x] Day 14: Block unsigned images with Kyverno

### Week 3: SRE and Observability
- [x] Days 15-16: Prometheus metrics, SLOs and burn-rate alerts
- [ ] Days 17-18: Distributed tracing with OpenTelemetry + Tempo
- [ ] Days 19-20: Argo Rollouts canary with automatic rollback
- [ ] Days 21-22: Chaos testing + written postmortem

### Week 4: Scale, Cost and Polish
- [ ] Days 23-24: Karpenter with spot instances
- [ ] Days 25-27: GitOps cleanup, documentation, architecture diagrams
- [ ] Days 28-30: Final full deployment on EKS, demo, write-up

---

## Repository Structure

```
platform-v2/
├── services/
│   ├── users-service/          # Auth: register, login, JWT
│   ├── notes-service/          # Notes CRUD (JWT-protected)
│   └── notifications-service/  # Event notifications
├── terraform/                  # AWS infrastructure (VPC, EKS, RDS)
├── gitops/                     # Helm chart + ArgoCD manifests
└── docs/                       # Architecture notes and diagrams
```

## Quick Start (Docker Compose)

Run all three services plus PostgreSQL with one command:

```bash
git clone https://github.com/Raani1011/platform-v2.git
cd platform-v2
cp .env.example .env        # then replace the placeholder values
docker compose up --build -d
docker compose ps
```

| Service | URL |
|---------|-----|
| users-service | http://localhost:8001 |
| notes-service | http://localhost:8002 |
| notifications-service | http://localhost:8003 |
| PostgreSQL | internal only, not exposed to the host |

---

## Services

### users-service (port 8001)

| Method | Endpoint | Description | Success | Errors |
|--------|----------|-------------|---------|--------|
| GET | `/health` | Health check | 200 | |
| POST | `/register` | Create a user (password hashed with bcrypt) | 201 | 409 duplicate email, 422 invalid input |
| POST | `/login` | Returns a JWT access token | 200 | 401 invalid credentials |

**Configuration** (environment variables):

| Variable | Default | Purpose |
|----------|---------|---------|
| `DATABASE_URL` | `sqlite:///./users.db` | Database connection. Pointed at PostgreSQL from Day 3 with no code change |
| `JWT_SECRET` | `dev-secret-change-me` | Token signing key. Supplied by Secrets Manager in the cloud |
| `TOKEN_EXPIRE_MINUTES` | `60` | Token lifetime |

**Run locally:**

```bash
cd services/users-service
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
uvicorn main:app --reload --port 8001
```

API docs are generated automatically at `http://localhost:8001/docs`.

### notes-service (port 8002)

Every endpoint except `/health` requires `Authorization: Bearer <token>` from users-service. Each user can only see and change their own notes.

| Method | Endpoint | Description | Success | Errors |
|--------|----------|-------------|---------|--------|
| GET | `/health` | Health check | 200 | |
| POST | `/notes` | Create a note (owner taken from the JWT) | 201 | 401, 422 |
| GET | `/notes` | List your notes, newest first | 200 | 401 |
| GET | `/notes/{id}` | Get one of your notes | 200 | 401, 404 |
| PUT | `/notes/{id}` | Partial update (title and/or content) | 200 | 401, 404, 422 |
| DELETE | `/notes/{id}` | Delete one of your notes | 204 | 401, 404 |

**Design decisions:**
- **Database-per-service:** notes-service has its own database and never reads the users table
- **Owner comes from the token:** `owner_id` is taken from the JWT `sub` claim, never from the request body
- **404 instead of 403:** another user's note returns 404, so the API doesn't even reveal that it exists
- **Strict token checks:** signature, expiry and HS256-only, using the same `JWT_SECRET` as users-service

**Configuration:** `DATABASE_URL` (default `sqlite:///./notes.db`), `JWT_SECRET` (must match users-service)

**Run locally:**

```bash
cd services/notes-service
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
uvicorn main:app --reload --port 8002
```

### notifications-service (port 8003)

An internal service that receives events from notes-service whenever a note is created, updated or deleted. It keeps the latest 100 events in memory and writes each one to its logs.

| Method | Endpoint | Description | Success | Errors |
|--------|----------|-------------|---------|--------|
| GET | `/health` | Health check | 200 | |
| POST | `/events` | Receive an event (`note.created`, `note.updated`, `note.deleted`) | 202 | 422 invalid event |
| GET | `/events` | List the latest events, newest first | 200 | |

**Design decisions:**
- **Non-blocking:** notes-service sends events with FastAPI `BackgroundTasks`, so the user gets their response before the event is sent
- **Failure-tolerant:** a 2-second timeout and a logged warning mean notes keep working even if notifications-service is down (tested by stopping the container)
- **Service discovery by name:** inside Docker Compose, notes-service reaches it at `http://notifications-service:8000`

---

## Infrastructure (Terraform)

All AWS infrastructure lives in `terraform/` and is created and destroyed each working session.

| File | What it builds |
|------|----------------|
| `versions.tf` | AWS and random providers, S3 remote state with native locking (no DynamoDB table needed) |
| `vpc.tf` | VPC across 2 AZs with public, private and database subnets, and a single NAT gateway |
| `eks.tf` | EKS 1.36 with a managed node group on **spot** instances (`t3.medium` / `t3a.medium`) |
| `rds.tf` | PostgreSQL 17 on `db.t4g.micro` in private subnets, reachable only from EKS nodes |
| `secrets.tf` | JWT key in Secrets Manager plus a least-privilege IAM role for External Secrets Operator |
| `outputs.tf` | Cluster name, RDS endpoint, secret ARNs and the kubectl command |

**Design decisions:**
- **Standard-support Kubernetes only:** versions were checked with `aws eks describe-cluster-versions` first, because extended support costs 6x more per hour
- **RDS instead of a Postgres pod:** no PVCs means no orphaned EBS volumes after teardown
- **AWS-managed DB password:** `manage_master_user_password` stores it in Secrets Manager, so it never appears in code or state
- **Private database:** `publicly_accessible = false`, and the security group allows port 5432 only from the EKS node security group
- **Clean teardown:** no final snapshot, no backups, no CloudWatch control-plane logs, no extra KMS key, and secrets deleted immediately

**Verified:** `pg_isready` from a pod inside the cluster returns *accepting connections*, while the same check from outside the VPC is blocked.

**Run it:**

```bash
cd terraform
terraform init
terraform plan -out=tfplan
terraform apply tfplan
aws eks update-kubeconfig --region ap-south-1 --name platform-v2-eks

# when finished
terraform destroy
```

---

## Secrets Management (External Secrets Operator)

No secret is typed, copied or committed. AWS generates the values, and External Secrets Operator delivers them into Kubernetes.

```mermaid
flowchart LR
    RDS[RDS generates DB password] --> SM[AWS Secrets Manager]
    TF[Terraform generates JWT key] --> SM
    SM -->|IRSA: read-only, 2 secrets| ESO[External Secrets Operator]
    ESO --> KS[Kubernetes Secrets in 'platform' namespace]
    KS --> APPS[Services and bootstrap Job]
```

- **Least privilege:** the ESO IAM role can be assumed only by the `external-secrets` service account, and can read only the RDS password and the JWT key
- **Git-safe manifests:** files in `gitops/secrets/` use placeholders (`${RDS_SECRET_ARN}`), filled in at apply time with `envsubst`
- **Bootstrap job:** `gitops/jobs/create-notes-db.yaml` uses the delivered password to create `notes_db` on RDS over SSL, and is safe to run more than once

**Run it** (after `terraform apply`):

```bash
helm repo add external-secrets https://charts.external-secrets.io
helm install external-secrets external-secrets/external-secrets \
  -n external-secrets --create-namespace \
  --set serviceAccount.annotations."eks\.amazonaws\.com/role-arn"=$(terraform -chdir=terraform output -raw eso_role_arn) \
  --wait

kubectl create namespace platform
kubectl apply -f gitops/secrets/cluster-secret-store.yaml
export RDS_SECRET_ARN=$(terraform -chdir=terraform output -raw rds_master_secret_arn)
envsubst < gitops/secrets/external-secrets.yaml | kubectl apply -f -

export RDS_HOST=$(terraform -chdir=terraform output -raw rds_endpoint)
envsubst < gitops/jobs/create-notes-db.yaml | kubectl apply -f -
```

> If `helm install` times out downloading the chart from GitHub, download the `.tgz` with `curl --retry 5` and install from the local file.

---

## Deployment (Helm + ArgoCD)

All three services are deployed by **ArgoCD** from this repository using the **app-of-apps** pattern and **one reusable Helm chart**.

```mermaid
flowchart TD
    ROOT[platform-root Application] --> APPS[gitops/argocd/apps/]
    APPS --> U[users-service]
    APPS --> N[notes-service]
    APPS --> NF[notifications-service]
    U & N & NF --> CHART[gitops/charts/platform-service]
    U -.values.-> UV[gitops/values/users-service.yaml]
    N -.values.-> NV[gitops/values/notes-service.yaml]
    NF -.values.-> NFV[gitops/values/notifications-service.yaml]
```

- **One chart, three values files:** the chart defines the Deployment and Service once, and each service only declares what differs (image, settings, secrets)
- **Built into the chart:** readiness and liveness probes on `/health`, CPU and memory requests and limits, non-root user, no privilege escalation, all Linux capabilities dropped
- **Secrets by reference only:** values files list *which* Secret and key to read; the values themselves come from External Secrets Operator
- **Safe DB connection:** services build the database URL with SQLAlchemy `URL.create()`, so special characters in the AWS-generated password are escaped correctly, and SSL is required
- **Self-healing:** `selfHeal: true` restores anything changed or deleted by hand (tested by deleting a Deployment)
- **Images:** `rania2609/platform-<service>:v1` on Docker Hub, with fixed version tags and never `latest`

**One-command setup after `terraform apply`:**

```bash
./scripts/bootstrap.sh
```

It connects kubectl, installs External Secrets Operator, syncs secrets from AWS, creates `notes_db`, installs ArgoCD and hands it the root app. It takes about 3 minutes.

**Test locally through a tunnel:**

```bash
kubectl port-forward -n platform svc/users-service 9001:80 &
kubectl port-forward -n platform svc/notes-service 9002:80 &
kubectl port-forward -n platform svc/notifications-service 9003:80 &
```

---

## Public Access (ALB Ingress)

The **AWS Load Balancer Controller** watches Kubernetes Ingresses and creates a real AWS Application Load Balancer from them. Both public services share **one ALB** through an Ingress group, with **path-based routing**:

| Path | Routed to | Public? |
|------|-----------|---------|
| `/register`, `/login` | users-service | Yes |
| `/notes`, `/notes/{id}` | notes-service | Yes (JWT required) |
| `/events` | notifications-service | **No.** There's no ALB rule, so it's reachable only inside the cluster |

**Design decisions:**
- **One ALB for all services** (`alb.ingress.kubernetes.io/group.name`), so there's one load balancer to pay for instead of one per service
- **`target-type: ip`:** the ALB sends traffic straight to pod IPs, skipping an extra hop through the nodes
- **Least-privilege controller:** its IAM role (IRSA) can be used only by the `aws-load-balancer-controller` service account
- **HTTPS-ready:** setting `ingress.host` and `ingress.certificateArn` in the values files adds an HTTPS listener with an HTTP-to-HTTPS redirect, with no template changes

**Verified from the public internet:** `/notes` without a token returns **401** (reaches the service and its JWT check), `/events` returns **404** (internal service not exposed), and register, login and create note all succeed through the ALB.

**Teardown:** the ALB is created by the controller, not Terraform, so it must be removed first, or `terraform destroy` gets stuck on the VPC. `scripts/teardown.sh` handles this: it stops ArgoCD, deletes the Ingresses, waits until AWS confirms the ALB is gone, then runs `terraform destroy`.

---

## Local Development (minikube)

The same platform runs on a laptop with minikube, deployed by ArgoCD from the **same Helm chart** as EKS. Only a thin local layer differs:

| | EKS | minikube |
|---|---|---|
| Helm chart | `gitops/charts/platform-service` | **same** |
| Values | `gitops/values/<service>.yaml` | same file **+** `gitops/values/local/<service>.yaml` on top |
| Database | Amazon RDS (SSL required) | Postgres pod with a 1 Gi volume (SSL off) |
| Secrets | External Secrets Operator from AWS Secrets Manager | Created by `bootstrap-local.sh`, with the **same Secret names** |
| Public access | ALB Ingress | `kubectl port-forward` |
| Root app | `gitops/argocd/root-app.yaml` | `gitops/argocd/root-local.yaml` |

**Layered values:** each local ArgoCD Application passes two values files to Helm, the base file then the local override. Helm merges them, so the local file only contains what's different (`DB_HOST`, `DB_SSLMODE`, `ingress.enabled`).

**Run it:**

```bash
minikube start --driver=docker --memory=8192 --cpus=4
./scripts/bootstrap-local.sh      # refuses to run unless kubectl points at minikube
kubectl get applications -n argocd
```

**Repository mirroring:** every `git push` goes to both GitHub (source of truth, read by ArgoCD) and GitLab (runs the CI pipeline), using two push URLs on the `origin` remote.

---

## CI Pipeline (GitLab CI)

Every push to GitLab runs `.gitlab-ci.yml`:

```
stage "test"   ->  test-users   test-notes   test-notifications     (pytest, in parallel)
                       |            |              |
stage "build"  ->  build-users  build-notes  build-notifications    (main branch only)
```

- **17 automated tests** across the three services cover health, validation (422), duplicate email (409), wrong password (401), the JWT check, owner taken from the token rather than the body, 404 for another user's note, partial updates, delete, notes still working while notifications is down, and event validation
- **A failing test blocks the image.** Each build `needs` its own test job, so broken code never becomes an image (proven by pushing a deliberately failing test: the build was skipped)
- **Only changed services run:** `rules: changes` skips services whose files didn't change, and a docs-only commit runs no pipeline at all
- **Images go to the GitLab Container Registry**, tagged with the commit ID (`$CI_COMMIT_SHORT_SHA`) for full traceability, and never `latest`
- **No stored credentials:** the pipeline logs in to the registry with `$CI_REGISTRY_USER` / `$CI_REGISTRY_PASSWORD`, which GitLab creates per job and expires afterwards
- **Tests stay out of production images** through `.dockerignore`

**Run the tests locally:**

```bash
cd services/users-service
pip install -r requirements.txt -r ../requirements-dev.txt
python -m pytest -q
```

---

## Security Scanning (Trivy)

Every image is scanned by [Trivy](https://trivy.dev) in GitLab CI right after it is built and pushed. The pipeline now runs **test → build → scan** (9 jobs).

**Security gate:** the scan job fails the pipeline if the image has any **fixable HIGH or CRITICAL** vulnerability (`--severity HIGH,CRITICAL --ignore-unfixed --exit-code 1`). A full JSON report of all findings is saved as a job artifact for 1 week.

**Why `--ignore-unfixed`:** most base-image findings have no patch released yet. Failing on those would block every build without improving security. The gate targets what we can actually fix.

**Image hardening (results on users-service):**

| | Before | After |
|---|---|---|
| Debian OS: HIGH | 54 (some fixable) | **0 fixable** |
| Python packages: HIGH | 5 | **0** |
| CRITICAL | 0 | **0** |

What changed in the Dockerfiles:
- `apt-get upgrade` applies the latest Debian security patches at build time
- `pip`, `setuptools` and `wheel` are removed after installing dependencies. The app never needs them at runtime, and they carried all 5 Python findings. Less software in the image means less attack surface.
- Still runs as a non-root user (uid 1000)

Run the same scan locally:

```bash
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v trivy-cache:/root/.cache/trivy \
  aquasec/trivy:0.73.0 image --severity HIGH,CRITICAL --ignore-unfixed <image>
```

Trivy is pinned to a specific version (0.73.0), never `latest`, as a supply-chain precaution: scanner images themselves can be compromised.

## Infrastructure-as-Code Scanning (Checkov)

[Checkov](https://www.checkov.io) scans the Terraform code and the **rendered** Helm chart (exactly what ArgoCD deploys) on every relevant push. Both jobs run in the GitLab CI `test` stage and fail the pipeline on any unexplained finding. The pipeline is now 12 jobs: code tests, IaC scans, image builds and image scans.

**Results**

| Scope | Before | After |
|---|---|---|
| Terraform | 16 passed, 19 failed | **21 passed, 0 failed, 14 skipped (documented)** |
| Kubernetes (rendered chart) | 247 passed, 31 failed | **266 passed, 0 failed, 12 skipped (documented)** |

**What was fixed**
- RDS security group has **no egress at all**: the database only answers connections and never calls out
- RDS: automated backups (1 day), automatic minor upgrades, tags copied to snapshots
- All Terraform modules pinned to **exact** versions instead of `~>` ranges
- Pods: **read-only root filesystem** (in-memory `/tmp` only), `seccompProfile: RuntimeDefault`, UID/GID **10001**, **no Kubernetes API token mounted**, explicit namespace

Verified on a running cluster:

~~~
$ kubectl exec deploy/users-service -- id
uid=10001 gid=10001
$ kubectl exec deploy/users-service -- touch /app/hacked.py
touch: cannot touch '/app/hacked.py': Read-only file system
$ kubectl exec deploy/users-service -- ls /var/run/secrets/kubernetes.io
ls: cannot access '/var/run/secrets/kubernetes.io': No such file or directory
~~~

**Accepted risks**: written in the code, never silently ignored. Each skip is a `#checkov:skip=` comment (Terraform) or a `checkov.io/skipN` annotation (Kubernetes) with its reason. Examples:
- Multi-AZ RDS: doubles cost; single AZ is fine for a short-lived environment
- Deletion protection: would block the scripted teardown run after every session
- RDS CloudWatch log exports: the log groups survive `terraform destroy` and would keep costing money
- Image digests: covered by cosign signing + Kyverno verification (Days 12-14)
- NetworkPolicies: need an enforcing CNI; planned as future work

Run locally:

~~~bash
docker run --rm -v "$PWD":/repo -w /repo bridgecrew/checkov:3.4.8 -d terraform --framework terraform --compact
~~~

## Image Signing (cosign, keyless)

Every image that passes the Trivy scan is signed in GitLab CI with [cosign](https://github.com/sigstore/cosign) using **keyless signing**. There is no private key to store, rotate or leak:

1. GitLab issues the job a short-lived OIDC identity token (`id_tokens` with `aud: sigstore`)
2. Sigstore's Fulcio swaps it for a 10-minute certificate bound to the pipeline identity
3. cosign signs the image **digest** (not the tag, because tags can be moved) and records it in the public Rekor transparency log
4. The same job verifies the signature immediately

Pipeline: **test → build → scan → sign** (15 jobs). Only images that pass the scan are signed. cosign is pinned (v3.1.3) and its download is checksum-verified.

**Verify any image yourself:**

~~~bash
cosign verify registry.gitlab.com/raani1011/platform-v2/users-service:<commit-sha> \
  --certificate-identity "https://gitlab.com/Raani1011/platform-v2//.gitlab-ci.yml@refs/heads/main" \
  --certificate-oidc-issuer https://gitlab.com
~~~

**Tested both ways:**

| Image | Result |
|---|---|
| Image built and signed by this pipeline | Verified |
| Same image, checked against a different signer identity | Rejected: `no matching CertificateIdentity found` |
| Old image that was never signed | Rejected: `no signatures found` |

Next: Kyverno will enforce this inside the cluster, so unsigned images are refused at deploy time.

## Admission Control (Kyverno)

[Kyverno](https://kyverno.io) v1.20 (Helm chart 3.10.0, pinned) checks every pod in the `platform` namespace **before it starts**. The policy (`gitops/policies/verify-signed-images.yaml`) is a modern CEL-based **ImageValidatingPolicy**: every platform-v2 image must carry a keyless cosign signature from **this repository's GitLab pipeline on `main`**, issued by `gitlab.com`.

**Rolled out the safe way: Audit first, then Enforce**

The policy started in `Audit` mode: report violations, block nothing. The audit immediately found a real problem:

| | Old images (`rania2609/...:v1` on Docker Hub) | Signed images (GitLab registry) |
|---|---|---|
| Signature | `no signatures found` | Verified |
| Reference | `does not have a digest` (tag only) | Pinned by digest |
| Kyverno result | PolicyViolation | **No violations** |

Fix: the Helm values now deploy the pipeline-signed GitLab images **pinned by digest** (`tag: "<commit>@sha256:..."`). Each digest was verified with `cosign verify` before it was written into the values. A tag can be moved; a digest cannot.

Because the audit is clean, switching the policy to `Deny` won't break anything. That is the point of auditing first.

Check it yourself:

~~~bash
kubectl get imagevalidatingpolicies
kubectl get events -n platform --field-selector reason=PolicyViolation
~~~

### Enforce mode (Day 14)

After a clean audit, the policy was switched to `validationActions: [Deny]` with `failurePolicy: Fail`: if Kyverno can't verify an image, the pod doesn't start.

- **The policy is managed by ArgoCD** (`gitops/argocd/apps*/policies.yaml`) with self-heal, so it can only be changed through Git
- **Kyverno is installed by the bootstrap scripts** (pinned chart 3.10.0), like the other cluster tools

**Tested by trying to break it:**

| Attempt | Result |
|---|---|
| `kubectl create deployment` with an unsigned image | Denied at admission: `no signatures found` |
| `kubectl run` with an unsigned image | Denied at admission: `no signatures found` |
| Recreate a pod from a signed image | Admitted and Running |
| `kubectl patch` the policy back to Audit | Reverted by ArgoCD self-heal within 10 seconds |

**Known scope:** the policy covers the `platform` namespace and this project's own images. Third-party images (Postgres locally, cluster add-ons) are not signature-checked.

## Observability (Prometheus)

Each service exposes `/metrics` (official `prometheus-client`, version pinned) with two signals users actually feel:

| Metric | Type | Labels |
|---|---|---|
| `http_requests_total` | Counter | `method`, `route`, `status` |
| `http_request_duration_seconds` | Histogram | `method`, `route` |

Requests are labelled by **route template** (`/notes/{note_id}`), never the raw URL, and unknown paths become `route="unmatched"`. This keeps the number of time series small (no cardinality explosion).

**kube-prometheus-stack** (chart 96.9.1, pinned) runs in the `monitoring` namespace. The Helm chart ships a **PodMonitor** per service, so every service is scraped automatically every 15s. Control-plane scraping (etcd, scheduler, controller manager) is disabled because those components aren't reachable on minikube or EKS. Unreachable targets would only produce permanent false alerts.

**Queries used:**

~~~
# Traffic by route and status
sum by (route, status) (rate(http_requests_total{namespace="platform"}[10m]))

# Error ratio (basis of an availability SLO)
sum(rate(http_requests_total{job="platform/users-service", status=~"4..|5.."}[10m]))
  / sum(rate(http_requests_total{job="platform/users-service"}[10m]))

# p95 latency per route (basis of a latency SLO)
histogram_quantile(0.95, sum by (le, route) (rate(http_request_duration_seconds_bucket{job="platform/users-service"}[10m])))
~~~

**What the data showed:** `/health` p95 was about 10 ms, while `/login` was in the 0.5–1 s bucket. bcrypt is slow on purpose, so a single latency target for every route would be wrong.

The metrics-enabled images went through the full pipeline (tested, scanned, signed) and were deployed by digest, so the Kyverno policy admitted them.

## Service Level Objectives

Every service gets its SLO, recording rules and alerts from the Helm chart (`templates/prometheusrule.yaml`), so a new service is covered automatically.

| | |
|---|---|
| **SLI** | Share of real requests that fail with **5xx**. `4xx` (like a wrong password) is the client's mistake, and `/health` probes are excluded. |
| **SLO** | **99.5%** over 30 days, so an error budget of **0.5%** (about 216 minutes of full outage per month) |
| **Latency** | p95 under **250 ms**, excluding `/login` (bcrypt is deliberately slow) |

**Multi-window burn-rate alerts** (Google SRE workbook):

| Alert | Condition | Severity |
|---|---|---|
| `SLOErrorBudgetFastBurn` | burn rate > 14.4× over **1h and 5m** (budget gone in ~2 days) | critical: page |
| `SLOErrorBudgetSlowBurn` | burn rate > 6× over **6h and 30m** (budget gone in ~5 days) | warning: ticket |
| `SLOLatencyHigh` | p95 > 250 ms for 10m | warning |

The long window proves the problem is real. The short window makes the alert stop as soon as the problem does.

### Game day: database outage

With steady traffic (2 req/s), ArgoCD's controller was paused (otherwise self-heal would undo the outage within seconds) and Postgres was scaled to 0.

| Time | Event | 5m error ratio | 1h error ratio | Alert |
|---|---|---|---|---|
| +0:00 | Database down | 0% | | inactive |
| +2:30 | Errors visible in metrics | 18.6% | | **pending** |
| +4:30 | `for: 2m` elapsed | 63.9% | | **firing** |
| +8:13 | Database restored | | | firing |
| +13:44 | Short window recovered | 0.0% | 31.2% | **resolved** |

- Before the outage: hundreds of `401` responses, **0%** SLO errors (client errors don't burn the budget)
- Only `users-service` alerted; services without failing traffic stayed quiet
- The alert cleared 5.5 minutes after the fix even though the 1h ratio was still 4× over the threshold. A single long window would have kept paging for 40+ minutes after recovery.
- Cost: about 8 minutes of outage, roughly **4% of the monthly error budget**

## Distributed Tracing (OpenTelemetry + Tempo)

Every service is traced with **OpenTelemetry auto-instrumentation**, with no changes to application code. The container starts with `opentelemetry-instrument uvicorn ...`, which hooks into FastAPI, httpx and SQLAlchemy. All 15 OTel packages are pinned (API/SDK `1.45.2`, instrumentations `0.66b2`), and the versions were chosen by letting pip resolve them against all three services' requirements in a throwaway Python 3.14 container.

- **Off by default:** the image sets `OTEL_TRACES_EXPORTER=none`, so tests and Docker Compose are unaffected
- **On in Kubernetes:** the Helm chart (`tracing.enabled`) sets the exporter, a per-service `OTEL_SERVICE_NAME` and the Tempo endpoint
- `/health` and `/metrics` are excluded from tracing
- **Tempo** (chart 1.24.4, pinned) receives spans over OTLP/HTTP on port 4318 and is a Grafana data source (`gitops/monitoring/grafana-datasources.yaml`)

**First trace: creating a note** (2 services, 12 spans, 405 ms):

| Span | Duration |
|---|---|
| `notes-service POST /notes` | 99 ms (what the user waits for) |
| `BackgroundTask send_event` | 306 ms (after the response is sent) |
| `notifications-service POST /events` | 7 ms |

The trace makes the design visible (the notification is sent after the user already has the response). It also exposed two things to investigate: about 300 ms spent between the two services, and missing database spans.

**Known limitation:** the single-binary `grafana/tempo` chart is deprecated. It's fine for a local learning setup; production should use `tempo-distributed`.

## Cost-Conscious Approach

- **Hybrid setup:** security and SRE work runs on local minikube for free. AWS is used only where real cloud resources are needed (about 8 of the 30 days).
- **AWS Budget alert** set before any infrastructure was created
- **Full teardown** after every AWS session, verified with a resource checklist
- Spot nodes, a single NAT gateway and single-AZ RDS keep each session cheap

---

## Author

**Rani Akashkore**: Backend & Cloud/DevOps Engineer

[GitHub](https://github.com/Raani1011) · [LinkedIn](https://www.linkedin.com/in/rani-akashkore-376109185) · [Docker Hub](https://hub.docker.com/u/rania2609)
