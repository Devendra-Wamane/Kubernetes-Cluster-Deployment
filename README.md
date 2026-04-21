# Simple Microservices Starter (Steps 1-6)

This project gives you a clean microservice setup with:

- **User Service** (Node.js)
- **Product Service** (Python/Flask)
- **API Gateway** (Node.js)
- **PostgreSQL Database** (for User Service)
- **Kubernetes Deployment** (via Minikube)
- **CI/CD Pipeline** (GitHub Actions + Docker + Kubernetes)
- **Observability Stack** (Prometheus + Grafana + ELK)

The goals:
1. Step 1: Understand service-to-service communication via REST + Docker
2. Step 2: Containerize with Docker Compose + real database
3. Step 3: Deploy to Kubernetes (locally via Minikube)
4. Step 4: Automate CI + CD (without Argo CD)
5. Step 6: Add production-like monitoring and logging

## Architecture

- `user-service` provides user data from PostgreSQL.
- `product-service` provides products and calls `user-service` to enrich owner information.
- `api-gateway` proxies `/users` and `/products`.

## Project Structure

```text
microservices-cicd-project/
│
├── .github/
│   └── workflows/
│       └── cicd.yml   # merge CI + CD (simple & clean)
│
├── services/
│   ├── user-service/
│   │   ├── src/
│   │   ├── Dockerfile
│   │   └── package.json
│   │
│   ├── product-service/
│   │   ├── app.py
│   │   ├── Dockerfile
│   │   └── requirements.txt
│
├── api-gateway/
│   ├── src/
│   ├── Dockerfile
│   └── package.json
│
├── database/
│   └── postgres/
│       ├── init.sql
│       └── Dockerfile (optional)
│
├── k8s/
│   ├── base/
│   │   ├── user-service/
│   │   │   ├── deployment.yaml
│   │   │   └── service.yaml
│   │   │
│   │   ├── product-service/
│   │   ├── api-gateway/
│   │   ├── postgres/
│   │   ├── configmap.yaml
│   │   └── secrets.yaml
│   │
│   ├── overlays/
│   │   ├── dev/
│   │   └── prod/
│   │
│   └── observability/
│       ├── prometheus/
│       ├── grafana/
│       └── elk/
│
├── docker-compose.yml
├── scripts/
│   ├── deploy.sh
│   └── cleanup.sh
│
├── README.md
└── .gitignore
```

## Local Docker Run

From the project root:

```bash
docker compose up --build
```

## Test Endpoints

```bash
curl http://localhost:3001/health
curl http://localhost:3002/health
curl http://localhost:3000/health
curl http://localhost:3000/users
curl http://localhost:3000/products/1
```

## Kubernetes Deployment

See [k8s/README-KUBERNETES.md](k8s/README-KUBERNETES.md) for comprehensive Minikube setup with:
- ✅ **Zero-Downtime Rolling Updates** (RollingUpdate strategy with maxUnavailable: 0)
- ✅ **Auto-Scaling with HPA** (CPU/Memory-based 2-5 replicas)
- ✅ **Pod Disruption Budgets** (High availability)
- ✅ **Resource Management** (CPU/Memory requests and limits)
- ✅ **Health Checks** (Liveness and readiness probes)

Quick start:
```bash
cd k8s
./deploy.sh deploy      # Full automated deployment
./deploy.sh verify       # Check deployment status
./deploy.sh test         # Test endpoints
./deploy.sh cleanup      # Delete all resources
```

For testing guide, see [k8s/TESTING-GUIDE.md](k8s/TESTING-GUIDE.md).

## Step 6: Monitoring and Logging

Observability manifests are under [k8s/observability/README.md](k8s/observability/README.md).

Included components:

- Prometheus for metrics scraping
- Grafana with a pre-provisioned microservices dashboard
- Elasticsearch + Logstash + Kibana for centralized logs
- Filebeat DaemonSet for container log shipping

Deploy everything:

```bash
kubectl apply -k k8s
```

## CI/CD (GitHub Actions + Docker + Kubernetes)

Workflows added:

- `.github/workflows/cicd.yml`
  - Runs CI image build checks on pull requests.
  - On push to `main`, builds and pushes images to GHCR.
  - Deploys to Kubernetes via `kubectl apply -k k8s` when `KUBE_CONFIG` is set.
  - Updates deployment images and waits for rollout.

### Required GitHub Repository Secret

Set this secret in your GitHub repo:

- `KUBE_CONFIG`: Raw kubeconfig content for your target cluster.

Generate value locally with:

```bash
cat ~/.kube/config
```

Then copy-paste entire content into repository secret `KUBE_CONFIG`.

### Container Registry

CD publishes images to GHCR using names:

- `ghcr.io/<owner>/microservices-user-service:<tag>`
- `ghcr.io/<owner>/microservices-product-service:<tag>`
- `ghcr.io/<owner>/microservices-api-gateway:<tag>`

Where `<tag>` is short commit SHA.

## Notes

- Kubernetes deployments use `imagePullPolicy: IfNotPresent` so registry images can be pulled in CD.
- If `KUBE_CONFIG` is not set, CD still builds and pushes images, but skips deployment.

## Quick Navigation

- [k8s/README.md](k8s/README.md)
- [.github/workflows/cicd.yml](.github/workflows/cicd.yml)
- [scripts/deploy.sh](scripts/deploy.sh)
- [scripts/cleanup.sh](scripts/cleanup.sh)
# Kubernetes-Cluster-Deployment
