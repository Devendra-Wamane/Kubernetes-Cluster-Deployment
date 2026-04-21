# Kubernetes Deployment Guide (Step 3)

This guide covers deploying the microservices stack to Kubernetes using Minikube locally.

## Prerequisites

- Docker installed
- Minikube installed (`minikube` binary)
- `kubectl` installed and configured

## Architecture

- **Namespace**: `microservices` (isolated environment)
- **Services**: User, Product, API Gateway (each with 2 replicas)
- **Database**: PostgreSQL (1 replica, persistent volume)
- **Configuration**: ConfigMaps (app settings) + Secrets (DB credentials)

## Setup & Deployment

### 1. Start Minikube Cluster

```bash
minikube start --driver docker
```

This creates a local Kubernetes cluster with:
- Kubernetes v1.35.1
- 2 CPUs, 3GB memory (default)
- Built-in storage provisioner

### 2. Build Images in Minikube

Configure Docker to use Minikube's Docker daemon, then build images:

```bash
eval $(minikube docker-env)
cd /path/to/microservices-cicd-project
docker build -t microservices-cicd-project-user-service:latest ./user-service
docker build -t microservices-cicd-project-product-service:latest ./product-service
docker build -t microservices-cicd-project-api-gateway:latest ./api-gateway
```

### 3. Apply Kubernetes Manifests

Deploy in order:

```bash
# Create namespace
kubectl apply -f k8s/namespace.yaml

# Create secrets and configs
kubectl apply -f k8s/secrets.yaml
kubectl apply -f k8s/configmap.yaml
kubectl apply -f k8s/postgres-init-configmap.yaml

# Create database
kubectl apply -f k8s/postgres-pvc.yaml
kubectl apply -f k8s/postgres-deployment.yaml
kubectl apply -f k8s/postgres-service.yaml

# Wait for database to be ready
kubectl wait --for=condition=ready pod -l app=postgres -n microservices --timeout=120s

# Deploy app services
kubectl apply -f k8s/user-service-deployment.yaml
kubectl apply -f k8s/user-service-service.yaml
kubectl apply -f k8s/product-service-deployment.yaml
kubectl apply -f k8s/product-service-service.yaml
kubectl apply -f k8s/api-gateway-deployment.yaml
kubectl apply -f k8s/api-gateway-service.yaml
```

Or apply everything at once:

```bash
kubectl apply -f k8s/
```

### 4. Verify Deployment

```bash
# Check all pods
kubectl get pods -n microservices

# Check services
kubectl get svc -n microservices

# Check deployments
kubectl get deployments -n microservices

# Expected output: 7 pods running (1 postgres, 2 user-service, 2 product-service, 2 api-gateway)
```

## Test Endpoints

### Port Forward to API Gateway

```bash
kubectl port-forward -n microservices svc/api-gateway 8080:3000
```

### Health Checks

```bash
curl http://localhost:8080/health
```

### Get All Users

```bash
curl http://localhost:8080/users | jq .
```

Expected:
```json
[
  {"id": 1, "name": "Alice", "email": "alice@example.com"},
  {"id": 2, "name": "Bob", "email": "bob@example.com"}
]
```

### Get Product with Owner Details

```bash
curl http://localhost:8080/products/1 | jq .
```

Expected (shows service-to-service communication):
```json
{
  "id": 1,
  "name": "Laptop",
  "owner": {
    "id": 1,
    "name": "Alice",
    "email": "alice@example.com"
  },
  "owner_id": 1
}
```

### Direct Service Access (within cluster)

```bash
# Access user-service directly
kubectl exec -it -n microservices pod/user-service-xxx -- curl http://user-service:3001/users

# Access product-service directly
kubectl exec -it -n microservices pod/product-service-xxx -- curl http://product-service:3002/products
```

## Configuration & Secrets Management

### ConfigMap (app-config)

Located in `k8s/configmap.yaml`:
- `USER_SERVICE_URL`: Service endpoint for user service
- `PRODUCT_SERVICE_URL`: Service endpoint for product service
- `POSTGRES_HOST`: Kubernetes service DNS name for PostgreSQL
- `POSTGRES_PORT`: Database port

### Secret (db-credentials)

Located in `k8s/secrets.yaml`:
- `POSTGRES_DB`: Database name
- `POSTGRES_USER`: Database user
- `POSTGRES_PASSWORD`: Database password

**Note**: In production, use external secret management (HashiCorp Vault, AWS Secrets Manager, etc.) instead of K8s Secrets.

## Database Inspection

### Check Database Contents

```bash
# Get postgres pod name
POD=$(kubectl get pods -n microservices -l app=postgres -o jsonpath='{.items[0].metadata.name}')

# Query users table
kubectl exec -it -n microservices $POD -- psql -U devuser -d users_db -c "SELECT * FROM users;"
```

## Scaling

### Scale Services

```bash
# Scale user-service to 3 replicas
kubectl scale deployment user-service -n microservices --replicas=3

# Scale product-service to 4 replicas
kubectl scale deployment product-service -n microservices --replicas=4

# Scale api-gateway to 3 replicas
kubectl scale deployment api-gateway -n microservices --replicas=3

# Check updated replica counts
kubectl get deployments -n microservices
```

## Logs & Debugging

### View Logs

```bash
# User service logs
kubectl logs -n microservices -l app=user-service --all-containers=true --tail=20

# Product service logs
kubectl logs -n microservices -l app=product-service --all-containers=true --tail=20

# API gateway logs
kubectl logs -n microservices -l app=api-gateway --all-containers=true --tail=20

# Postgres logs
kubectl logs -n microservices -l app=postgres
```

### Describe Resources

```bash
# Describe a pod for events and status
kubectl describe pod -n microservices <pod-name>

# Describe a service
kubectl describe svc -n microservices user-service

# Describe a deployment
kubectl describe deployment -n microservices user-service
```

### Shell into a Pod

```bash
kubectl exec -it -n microservices <pod-name> -- /bin/sh
```

## Cleanup

### Remove Everything

```bash
# Delete entire namespace (removes all resources)
kubectl delete namespace microservices

# Or selectively:
kubectl delete deployment --all -n microservices
kubectl delete service --all -n microservices
kubectl delete configmap --all -n microservices
kubectl delete secret --all -n microservices
kubectl delete pvc --all -n microservices
```

### Stop Minikube

```bash
minikube stop
```

### Delete Minikube Cluster

```bash
minikube delete
```

## Manifest Files Overview

| File | Purpose |
|------|---------|
| `namespace.yaml` | Create isolated namespace |
| `secrets.yaml` | DB credentials |
| `configmap.yaml` | App configuration |
| `postgres-init-configmap.yaml` | DB initialization SQL |
| `postgres-pvc.yaml` | Persistent storage claim |
| `postgres-deployment.yaml` | PostgreSQL deployment with init |
| `postgres-service.yaml` | Postgres ClusterIP service |
| `user-service-deployment.yaml` | 2 replicas of user-service |
| `user-service-service.yaml` | User service ClusterIP |
| `product-service-deployment.yaml` | 2 replicas of product-service |
| `product-service-service.yaml` | Product service ClusterIP |
| `api-gateway-deployment.yaml` | 2 replicas of api-gateway |
| `api-gateway-service.yaml` | Gateway NodePort service |

## Key Kubernetes Concepts Used

1. **Namespaces**: Logical isolation (`microservices`)
2. **Deployments**: Replica management and rolling updates
3. **Services**: Internal networking (ClusterIP) and external access (NodePort)
4. **ConfigMaps**: Non-sensitive configuration
5. **Secrets**: Sensitive data (credentials)
6. **PersistentVolumeClaims**: Data persistence across restarts
7. **Liveness/Readiness Probes**: Health checks and auto-restart
8. **Label Selectors**: Resource grouping and templating

## Next Steps

1. **Add Ingress**: Replace NodePort with Ingress controller for better routing
2. **Add HPA**: Horizontal Pod Autoscaler for automatic scaling
3. **Add Network Policies**: Restrict inter-pod communication
4. **Add Resource Limits**: CPU/memory quotas per pod
5. **Use Kustomize/Helm**: For environment-specific configurations
6. **Add Monitoring**: Prometheus + Grafana for observability
7. **Add CI/CD**: GitHub Actions to build and deploy to K8s
