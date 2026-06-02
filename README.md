# hello-platform

---

## Table of Contents

1. [Overview](#overview)
2. [Architecture Diagram](#architecture-diagram)
3. [Repository Structure](#repository-structure)
4. [Setup Instructions](#setup-instructions)
5. [Design Decisions](#design-decisions)
6. [Security Approach](#security-approach)
7. [Observability](#observability)
8. [Reliability & Operations](#reliability--operations)
9. [CI/CD Pipeline](#cicd-pipeline)

---

## Overview

### What Was Built

A containerised Python/FastAPI "Hello World" API service deployed on **AWS ECS Fargate** behind an **Application Load Balancer** with HTTPS termination. All infrastructure is defined in modular Terraform, backed by S3 remote state with DynamoDB locking, and deployed through a GitHub Actions pipeline.

### Architectural Summary

```

Internet
   │
   ▼
[Application Load Balancer]  ←── public subnets, 2 AZs
   │  HTTP → HTTPS redirect
   │  TLS terminated (ACM cert)
   ▼
[ECS Fargate Tasks]  ←── private subnets, 2 AZs
   │  Python/FastAPI, port 8080
   │  Pulled from ECR (immutable tags)
   ▼
[CloudWatch Logs + Alarms]

```

Traffic never reaches a task directly from the internet. Tasks sit in private subnets and access the internet only through a NAT Gateway (for ECR pulls, CloudWatch API calls, etc.). The ALB is the single ingress point, enforcing TLS and routing to healthy targets.

---

## Architecture Diagram

```
┌─────────────────────────────────────────────────────────────────────────┐
│  AWS Account                                                            │
│                                                                         │
│  ┌─────────────────────────── VPC 10.10.0.0/16 ──────────────────────┐ │
│  │                                                                     │ │
│  │  ┌─────────── Public Subnets ──────────────────────────────────┐   │ │
│  │  │  10.10.0.0/24 (us-east-1a)  │  10.10.1.0/24 (us-east-1b)   │   │ │
│  │  │                                                              │   │ │
│  │  │   ┌──────────────────────────────────┐                       │   │ │
│  │  │   │  Application Load Balancer       │                       │   │ │
│  │  │   │  • HTTP (80) → HTTPS redirect    │                       │   │ │
│  │  │   │  • HTTPS (443) with ACM cert     │                       │   │ │
│  │  │   │  • Security group: 80,443 only   │                       │   │ │
│  │  │   └──────────────────┬───────────────┘                       │   │ │
│  │  │                      │                                        │   │ │
│  │  │   ┌──────────────────┘                                        │   │ │
│  │  │   │  NAT Gateway (1x, EIP attached)                           │   │ │
│  │  └───┼──────────────────────────────────────────────────────────┘   │ │
│  │      │                                                               │ │
│  │      │ (outbound only)                                               │ │
│  │      ▼                                                               │ │
│  │  ┌─────────── Private Subnets ─────────────────────────────────┐   │ │
│  │  │  10.10.10.0/24 (us-east-1a) │ 10.10.11.0/24 (us-east-1b)   │   │ │
│  │  │                                                              │   │ │
│  │  │   ┌──────────────────────────────────┐                       │   │ │
│  │  │   │  ECS Fargate Tasks               │                       │   │ │
│  │  │   │  • Python / FastAPI              │                       │   │ │
│  │  │   │  • Port 8080                     │                       │   │ │
│  │  │   │  • Security group: from ALB only │                       │   │ │
│  │  │   │  • Non-root user (UID 1001)      │                       │   │ │
│  │  │   └──────────────────────────────────┘                       │   │ │
│  │  └──────────────────────────────────────────────────────────────┘   │ │
│  │                                                                     │ │
│  │  ┌─────────────────────── AWS Services ──────────────────────────┐ │ │
│  │  │  ECR (private, immutable tags, scan on push)                  │ │ │
│  │  │  CloudWatch Logs  /ecs/hello-platform/dev                     │ │ │
│  │  │  CloudWatch Alarms: CPU high, running-tasks = 0               │ │ │
│  │  │  Secrets Manager  (secret injection at task start)            │ │ │
│  │  │  S3 + DynamoDB    (Terraform remote state + lock)             │ │ │
│  │  └───────────────────────────────────────────────────────────────┘ │ │
│  └──────────────────────────────────────────────────────────────────── ┘ │
└─────────────────────────────────────────────────────────────────────────┘

Security:
  🔒 Internet → ALB:       ports 80, 443 only
  🔒 ALB → ECS tasks:      port 8080, from ALB security group only
  🔒 ECS → AWS services:   via NAT GW outbound (no inbound from internet)
  🔒 State bucket:         encrypted, versioned, public access blocked
  🔒 Secrets:              injected at runtime via Secrets Manager (never in env vars)
```

---

## Repository Structure

```
hello-platform/
├── app/
│   ├── main.py              # FastAPI application (GET /, /health, /info)
│   ├── requirements.txt     # Pinned Python dependencies
│   └── Dockerfile           # Multi-stage build (builder → runtime, non-root)
│
├── terraform/
│   ├── bootstrap/
│   │   └── main.tf          # One-time: creates S3 state bucket + DynamoDB lock
│   │
│   ├── modules/
│   │   ├── networking/      # VPC, subnets, IGW, NAT GW, route tables
│   │   ├── ecr/             # ECR repo, lifecycle policy, repo policy
│   │   ├── iam/             # Task execution role + task role (least privilege)
│   │   ├── alb/             # ALB, target group, HTTP→HTTPS listener, HTTPS listener
│   │   ├── ecs/             # Cluster, task definition, service, autoscaling
│   │   └── observability/   # CloudWatch alarms + dashboard
│   │
│   └── environments/
│       └── dev/
│           ├── backend.tf       # S3 remote state configuration
│           ├── main.tf          # Module composition
│           ├── variables.tf     # Variable declarations
│           ├── terraform.tfvars # Dev-specific values
│           └── outputs.tf       # ALB DNS, ECR URL, cluster name, etc.
│
├── .github/
│   └── workflows/
│       └── ci.yml           # 5-stage GitHub Actions pipeline
│
│── README.md
│
└── Architecture.drawio
```

---

## Setup Instructions

### Prerequisites

| Tool | Version | Install |
|------|---------|---------|
| Terraform | ≥ 1.7 | [terraform.io](https://www.terraform.io/downloads) |
| AWS CLI | ≥ 2.x | [aws.amazon.com/cli](https://aws.amazon.com/cli) |
| Docker | ≥ 24 | [docs.docker.com](https://docs.docker.com/get-docker) |
| Git | any | package manager |

You need an AWS account with sufficient permissions (`AdministratorAccess` for initial setup, or a scoped policy that includes ECR, ECS, VPC, IAM, CloudWatch, ACM, S3, DynamoDB).

### Step 1 — Bootstrap Remote State

This step creates the S3 bucket and DynamoDB table that Terraform uses for state.
Run once per AWS account.

```bash
cd terraform/bootstrap

# Authenticate with AWS
aws configure  # or: export AWS_PROFILE=your-profile

# Initialise with local state (bootstrap manages itself)
terraform init

# Create the state infrastructure
terraform apply \
  -var="aws_region=us-east-1" \
  -var="project=hello-platform"

# Note the outputs — you need them for Step 3
terraform output
```

### Step 2 — Create an ACM Certificate

```bash
# Request a certificate (DNS validation recommended)
aws acm request-certificate \
  --domain-name "api.dev.yourdomain.com" \
  --validation-method DNS \
  --region us-east-1

# Complete DNS validation by adding the CNAME records printed by:
aws acm describe-certificate \
  --certificate-arn <CERT_ARN> \
  --query "Certificate.DomainValidationOptions"
```

### Step 3 — Configure the Dev Environment

```bash
cd terraform/environments/dev

# Edit backend.tf — replace placeholders with bootstrap output values
# Edit terraform.tfvars — update acm_certificate_arn with Step 2 output
```

### Step 4 — Deploy Infrastructure

```bash
# Initialise with remote backend
terraform init \
  -backend-config="bucket=hello-platform-tf-state-<ACCOUNT_ID>" \
  -backend-config="key=hello-platform/dev/terraform.tfstate" \
  -backend-config="region=us-east-1" \
  -backend-config="dynamodb_table=hello-platform-tf-lock"

# Review what will be created
terraform plan

# Apply (~5 minutes for VPC + NAT GW + ALB + ECS)
terraform apply
```

### Step 5 — Build and Push the Docker Image

```bash
# Authenticate Docker to ECR
aws ecr get-login-password --region us-east-1 | \
  docker login --username AWS \
  --password-stdin <ACCOUNT_ID>.dkr.ecr.us-east-1.amazonaws.com

# Build the image
cd app
docker build -t hello-platform:v1.0.0 .

# Tag and push
docker tag hello-platform:v1.0.0 \
  <ECR_REPO_URL>:v1.0.0
docker push <ECR_REPO_URL>:v1.0.0

# The ECR URL is in the Terraform output:
# terraform -chdir=terraform/environments/dev output ecr_repository_url
```

### Step 6 — Update the ECS Service

```bash
cd terraform/environments/dev
terraform apply -var="image_tag=v1.0.0"
```

### Step 7 — Verify

```bash
# Get the ALB DNS name
ALB=$(terraform -chdir=terraform/environments/dev output -raw alb_dns_name)

# Test the API (use -k for self-signed; with a valid ACM cert you don't need it)
curl https://$ALB/
# {"application":"hello-platform","environment":"dev","version":"v1.0.0"}

curl https://$ALB/health
# {"status":"healthy","application":"hello-platform"}
```

### Cleanup

```bash
cd terraform/environments/dev
terraform destroy

# To remove the state backend (ONLY if decommissioning entirely):
# cd terraform/bootstrap && terraform destroy
```

---

## Design Decisions

### Cloud Provider: AWS

**Choice: AWS** with full awareness of Amrize's AWS-primary, growing-GCP context.

AWS was selected for the following reasons:

- **Alignment with Amrize's primary cloud** — The challenge states AWS is primary; building the platform foundation there delivers the most immediate organisational value.
- **ECS Fargate maturity** — ECS Fargate is a battle-tested serverless container runtime with predictable pricing and minimal operational overhead. The equivalent on GCP (Cloud Run) is excellent but less familiar to the broader AWS-oriented team.
- **Module reusability** — The Terraform modules created here (`networking`, `iam`, `ecs`, `alb`, `observability`) are directly reusable across business units running on AWS. A GCP mirror could be built with the same module contract by swapping providers.

### Compute: ECS Fargate (vs. EKS, EC2, App Runner, Cloud Run)

| Option | Decision | Reasoning |
|--------|----------|-----------|
| **ECS Fargate** | ✅ Chosen | No cluster nodes to manage. Integrates natively with ALB, IAM, CloudWatch. Right-sized for this workload. Familiar to most AWS teams. |
| EKS | ❌ Over-engineered | Kubernetes adds significant operational overhead (node groups, CNI, RBAC, CRDs) for a single stateless service. Justified when >10 services or platform capabilities (service mesh, GitOps) are needed. |
| EC2 | ❌ Under-abstracted | Requires OS patching, AMI management, auto-scaling group tuning. Not appropriate for a new platform foundation. |
| App Runner | ❌ Too opinionated | App Runner simplifies deployment but abstracts away VPC networking control needed for enterprise compliance (private subnets, security groups). |

### Application: Python / FastAPI

- **FastAPI** provides async HTTP handling, automatic JSON serialisation, and built-in OpenAPI docs.
- **Lightweight**: the final Docker image is ~150 MB (Python 3.12-slim base + two small packages).
- **Production patterns**: structured JSON logging, middleware for request tracing, graceful shutdown via uvicorn SIGTERM handling, `/health` endpoint.

### Terraform Structure: Modules + Environments

The `modules/` + `environments/` pattern was chosen deliberately to enable:

1. **Reuse**: The same networking/ECS/observability modules can be used in `environments/staging/` and `environments/prod/` without code duplication.
2. **Separation of concerns**: Infrastructure building blocks (modules) are versioned independently from environment configuration (tfvars).
3. **Platform standardisation**: These modules are candidates for an internal Terraform module registry (Terraform Cloud or a Git-based registry), enabling other business units to consume them as published versions.

**Which parts I would standardise as reusable platform capabilities across the organisation:**

| Module | Standardisation scope |
|--------|----------------------|
| `networking` | Enterprise VPC template; standardise CIDR allocation strategy and subnet naming across BUs |
| `iam` | Task execution role and policy patterns; publish as a module that accepts `service_name` |
| `observability` | Alarm templates; publish as a module with opinionated defaults (CPU, memory, error rate) |
| `ecr` | Registry + lifecycle policy; mandate image scanning and immutable tags org-wide |
| `alb` | Ingress pattern; standardise SSL policy and access log config |

### Fargate Spot Strategy

The ECS cluster uses a `FARGATE` base of 1 + `FARGATE_SPOT` weight 4. This delivers:
- **Dev**: cost savings of ~60-70% on non-base tasks.
- **Prod**: the `FARGATE` base ensures at least 1 task survives Spot reclamations; scale `base` to match minimum required capacity.

---

## Security Approach

### Secrets Management

**No hardcoded secrets exist in this repository.** The approach:

1. **Environment variables (non-sensitive)**: `APP_NAME`, `ENVIRONMENT`, `APP_VERSION` are injected via the ECS task definition `environment` block. They are not sensitive.
2. **Secrets (sensitive)**: Would be stored in **AWS Secrets Manager** under a path-based hierarchy (`hello-platform/dev/db-password`). The task definition `secrets` block references them by ARN — ECS fetches the value at task start and injects it as an env var. The plaintext value never appears in Terraform state, logs, or the container filesystem.
3. **IAM for Secrets Manager**: The task execution role has a scoped policy allowing `secretsmanager:GetSecretValue` only on `arn:aws:secretsmanager:*:secret:hello-platform/dev/*`.

### IAM Least Privilege

Two separate roles are created:

- **Task Execution Role**: Used by the ECS agent (not the app). Permissions: ECR pull, CloudWatch log stream creation, Secrets Manager read (scoped to this service's secrets).
- **Task Role**: Assumed by the running application. Starts with only `cloudwatch:PutMetricData` scoped to the service's namespace. Future capabilities are added explicitly.

This separation means a container escape cannot leverage the ECR pull or CloudWatch write permissions on the execution role.

### Network Isolation

- ECS tasks run in **private subnets** with no public IP.
- The ECS security group allows inbound traffic **only from the ALB security group** on port 8080.
- The ALB security group allows inbound on 80/443 only.
- State file: S3 bucket with versioning, encryption (AES-256), and all public access blocked.

### TLS

- ALB terminates TLS with an ACM-managed certificate (auto-renewed).
- SSL policy `ELBSecurityPolicy-TLS13-1-2-2021-06` — supports TLS 1.3, minimum TLS 1.2.
- HTTP (port 80) is permanently redirected (301) to HTTPS.

### Container Hardening

- Multi-stage build — no compiler toolchain in the runtime image.
- Non-root user (UID 1001) in the final stage.
- ECR image scanning on push (Amazon Inspector integration).
- Trivy container scan in CI before any image is pushed to ECR.

---

## Observability

For a dev environment this implementation includes:

| Signal | Implementation |
|--------|---------------|
| **Logs** | CloudWatch Logs `/ecs/hello-platform/dev` via `awslogs` driver; JSON-structured lines |
| **CPU Alarm** | CloudWatch alarm: CPU > 80% for 5 minutes |
| **Running Tasks Alarm** | CloudWatch alarm: RunningTaskCount < 1 (service is down) |
| **Health Endpoint** | `GET /health` → `{"status": "healthy"}` used by ALB and ECS health checks |
| **Dashboard** | CloudWatch dashboard: CPU%, Memory%, ALB request count, 5xx errors, p99 latency |

**Structured logging**: The application emits JSON log lines, making them queryable with CloudWatch Insights:

```sql
-- Example CloudWatch Logs Insights query: p99 response time by endpoint
fields @timestamp, path, duration_ms
| filter ispresent(duration_ms)
| stats pct(duration_ms, 99) as p99_ms by path
| sort p99_ms desc
```

**Production additions** (not in scope for this challenge, documented for completeness):
- Distributed tracing with AWS X-Ray.
- Custom business metrics via EMF (Embedded Metrics Format).
- Synthetic canary in CloudWatch Synthetics hitting `/health` every minute.
- SNS topic wired to alarms for PagerDuty/Slack notifications.

---

## Reliability & Operations

### Scaling Strategy

| Layer | Mechanism | Trigger |
|-------|-----------|---------|
| ECS tasks | Application Auto Scaling (Target Tracking) | CPU > 70% for 1 minute |
| ECS tasks | Scheduled scaling | Could add scale-out before known peak hours |
| ALB | Managed by AWS | Scales automatically with traffic |
| Fargate | Managed by AWS | No node capacity to manage |

Scale-in cooldown is 300 seconds to avoid flapping; scale-out cooldown is 60 seconds for fast response.

### Deployment and Rollback Approach

**Rolling deployment** (current):
- `deployment_minimum_healthy_percent = 100`: new tasks start before old ones stop — zero downtime.
- `deployment_maximum_percent = 200`: allows double capacity during the transition.
- **Deployment circuit breaker**: if the new task fails health checks, ECS automatically rolls back to the previous task definition revision.

**Manual rollback**:
```bash
# Roll back to a previous image tag via Terraform
terraform apply -var="image_tag=v0.9.0"
```

---

## CI/CD Pipeline

The GitHub Actions pipeline has five stages:

```
PR:                    main branch:
  ├── TF Validate        ├── Docker Build & Push (ECR)
  ├── Security Scan      └── Terraform Apply (+ manual gate)
  └── TF Plan
```

**Authentication**: AWS credentials are obtained via **OIDC** (OpenID Connect), not static access keys. GitHub requests a short-lived token from AWS STS — no secrets rotation required, sessions expire automatically.

**Secrets stored in GitHub**:
- `AWS_ROLE_ARN` — IAM role ARN for OIDC assumption
- `AWS_REGION` — deployment region
- `TF_STATE_BUCKET` — bootstrap output
- `TF_LOCK_TABLE` — bootstrap output

**Quality gates** (soft-fail in dev, should be hard-fail in prod):
- `terraform fmt -check` — enforces code style
- `terraform validate` — catches syntax errors before any resources are created
- `tfsec` — IaC security misconfiguration detection
- `trivy` — container CVE scan (CRITICAL/HIGH)

---

### If I Were Starting Over

1. **VPC Endpoints first**: Add ECR and CloudWatch Logs VPC endpoints from the start. This eliminates the NAT Gateway cost for AWS API calls (the largest single line item) and removes a network path.
2. **Use `terragrunt` for DRY environments**: The `environments/dev/main.tf` is mostly a pass-through to modules. Terragrunt's `include` blocks would eliminate the repetition and make adding `staging`/`prod` a one-line change.
3. **Policy-as-code**: Add Open Policy Agent (OPA) or Sentinel policies to enforce tagging standards, approved AMIs, and maximum IAM permissions before `terraform apply`.
