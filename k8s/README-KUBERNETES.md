# Kubernetes Cluster Deployment (Step 3 - Enhanced)

This guide covers deploying the microservices stack to Kubernetes using Minikube with advanced features like **zero-downtime rolling updates** and **auto-scaling**.

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────┐
│          Minikube Kubernetes Cluster                         │
├─────────────────────────────────────────────────────────────┤
│ Namespace: microservices                                     │
│                                                              │
│ ┌─────────────────────────────────────────────────────────┐ │
│ │ API Gateway (NodePort Service)                          │ │
│ │ ├─ Replicas: 2-5 (auto-scaled via HPA)                 │ │
│ │ ├─ RollingUpdate Strategy (0 downtime)                 │ │
│ │ └─ CPU: 100m-500m | Memory: 64-256Mi                   │ │
│ └─────────────────────────────────────────────────────────┘ │
│        ↓                              ↓                     │
│ ┌─────────────────────┐    ┌─────────────────────────────┐  │
│ │ User Service        │    │ Product Service             │  │
│ │ Replicas: 2-5       │    │ Replicas: 2-5               │  │
│ │ HPA: CPU 70%        │    │ HPA: CPU 70%, Memory 80%    │  │
│ │                     │    │                             │  │
│ └─────────────────────┘    └─────────────────────────────┘  │
│        ↓                                                     │
│ ┌─────────────────────────────────────────────────────────┐ │
│ │ PostgreSQL (ClusterIP Service)                          │ │
│ │ ├─ Replicas: 1                                          │ │
│ │ ├─ PersistentVolume: 10Gi                               │ │
│ │ └─ CPU: 250m-1000m | Memory: 256-512Mi                 │ │
│ └─────────────────────────────────────────────────────────┘ │
│                                                              │
│ Monitoring Stack:                                            │
│ ├─ Prometheus (metrics collection)                          │
│ ├─ Grafana (visualization)                                  │
│ └─ ELK Stack (logs: Elasticsearch, Logstash, Kibana)       │
└─────────────────────────────────────────────────────────────┘
```

## Prerequisites

- Docker installed
- Minikube installed (`minikube` binary)
- `kubectl` installed and configured
- 4+ CPUs and 8GB+ RAM available
- Bash shell

> **System Requirements**: Ensure your machine has at least 4 CPU cores and 8GB RAM for optimal Minikube performance.

## Key Features

### 1. Zero-Downtime Rolling Updates

Each deployment uses `RollingUpdate` strategy:

```yaml
strategy:
  type: RollingUpdate
  rollingUpdate:
    maxSurge: 1        # One extra pod can be created
    maxUnavailable: 0  # No pods unavailable during update
minReadySeconds: 10    # Pod must be ready for 10s before serving
```

**Benefits**:
- New version gradually replaces old version
- No service interruption during updates
- Automatic rollback if new version fails health checks
- Graceful shutdown with 30-second termination grace period

### 2. Horizontal Pod Autoscaler (HPA)

Each service (except PostgreSQL) has HPA configured:

```yaml
minReplicas: 2
maxReplicas: 5
metrics:
  - cpu: 70% utilization
  - memory: 80% utilization
```

**Scaling Behavior**:
- **Scale Up**: Immediate (60s stabilization), 100% increase per 30s
- **Scale Down**: Conservative (300s stabilization), 50% decrease per 60s
- Prevents rapid oscillation between scale up/down

### 3. Pod Disruption Budgets (PDB)

Ensures at least 1 replica of each service is always available:
- `minAvailable: 1` prevents accidental disruption during cluster operations
- Allows safe node maintenance and evictions
- Maintains service availability during updates

### 4. Resource Management

Each pod has defined resource requests and limits:

| Service | CPU Request | CPU Limit | Memory Request | Memory Limit |
|---------|-------------|-----------|----------------|--------------|
| User Service | 100m | 500m | 64Mi | 256Mi |
| Product Service | 100m | 500m | 64Mi | 256Mi |
| API Gateway | 100m | 500m | 64Mi | 256Mi |
| PostgreSQL | 250m | 1000m | 256Mi | 512Mi |

- **Requests**: Guaranteed minimum resources
- **Limits**: Maximum resource consumption

### 5. Health Checks

Each service has two health checks:

- **Liveness Probe**: Restarts unhealthy pods
- **Readiness Probe**: Removes unhealthy pods from load balancer

```yaml
livenessProbe:
  httpGet: /health
  initialDelaySeconds: 15  # Wait before first check
  periodSeconds: 10        # Check every 10s
  timeoutSeconds: 5
  failureThreshold: 3      # Restart after 3 failures

readinessProbe:
  initialDelaySeconds: 5
  periodSeconds: 5
  failureThreshold: 2
```

## Quick Start

### 1. Full Automated Deployment

```bash
cd k8s
./deploy.sh deploy
```

This command:
- ✅ Checks prerequisites
- ✅ Starts Minikube cluster
- ✅ Builds Docker images
- ✅ Deploys all manifests
- ✅ Verifies all pods are running
- ✅ Tests endpoints
- ✅ Shows summary

### 2. Manual Deployment

If you prefer step-by-step control:

```bash
# Start Minikube
minikube start --driver docker --cpus 4 --memory 8192 --addons metrics-server

# Configure Docker
eval $(minikube docker-env)

# Build images
cd ..
docker build -t microservices-cicd-project-user-service:latest ./user-service
docker build -t microservices-cicd-project-product-service:latest ./product-service
docker build -t microservices-cicd-project-api-gateway:latest ./api-gateway

# Deploy manifests
cd k8s
kubectl apply -f namespace.yaml
kubectl apply -f secrets.yaml
kubectl apply -f configmap.yaml
kubectl apply -f postgres-init-configmap.yaml
kubectl apply -f postgres-pvc.yaml
kubectl apply -f postgres-deployment.yaml
kubectl apply -f postgres-service.yaml

# Wait for PostgreSQL
kubectl wait --for=condition=ready pod -l app=postgres -n microservices --timeout=120s

# Deploy application services
kubectl apply -f user-service-deployment.yaml
kubectl apply -f user-service-service.yaml
kubectl apply -f user-service-hpa.yaml
kubectl apply -f product-service-deployment.yaml
kubectl apply -f product-service-service.yaml
kubectl apply -f product-service-hpa.yaml
kubectl apply -f api-gateway-deployment.yaml
kubectl apply -f api-gateway-service.yaml
kubectl apply -f api-gateway-hpa.yaml

# Apply Pod Disruption Budgets
kubectl apply -f pod-disruption-budgets.yaml

# Deploy observability stack
kubectl apply -k observability
```

## Verification

### Check Deployment Status

```bash
# Simple check
./deploy.sh verify

# Or manually:
kubectl get all -n microservices
kubectl get hpa -n microservices
kubectl get pdb -n microservices
```

### Expected Output

```
NAME                                READY   STATUS    RESTARTS   AGE
pod/postgres-7d4c9f5f9b-h2k7n       1/1     Running   0          2m
pod/user-service-5f8c7b9c-k9m2l     1/1     Running   0          1m30s
pod/user-service-5f8c7b9c-p8r3q     1/1     Running   0          1m30s
pod/product-service-6d7a1c8b-j7l2k  1/1     Running   0          1m20s
pod/product-service-6d7a1c8b-q9m3r  1/1     Running   0          1m20s
pod/api-gateway-7e5f1a2d-l2k9j      1/1     Running   0          1m
pod/api-gateway-7e5f1a2d-m3r4s      1/1     Running   0          50s

NAME                           REFERENCE                    TARGETS          MINPODS  MAXPODS  REPLICAS  AGE
horizontalpodautoscaler/api-gateway-hpa     Deployment/api-gateway     5%/70%, 8%/80%   2        5        2         1m
horizontalpodautoscaler/product-service-hpa Deployment/product-service 3%/70%, 6%/80%   2        5        2         1m
horizontalpodautoscaler/user-service-hpa    Deployment/user-service    4%/70%, 7%/80%   2        5        2         1m
```

## Test Endpoints

### Access Services via Port Forwarding

```bash
# Terminal 1: API Gateway
kubectl port-forward -n microservices svc/api-gateway 8080:3000

# Terminal 2: User Service
kubectl port-forward -n microservices svc/user-service 8001:3001

# Terminal 3: Product Service
kubectl port-forward -n microservices svc/product-service 8002:3002
```

### Test API Endpoints

```bash
# Health check
curl http://localhost:8080/health

# Get all users
curl http://localhost:8080/users

# Get product with enriched user data
curl http://localhost:8080/products/1

# View metrics (for monitoring)
curl http://localhost:8080/metrics
```

## Zero-Downtime Deployment

### Update Image (Rolling Update)

```bash
# Update API Gateway to new version
kubectl set image deployment/api-gateway \
  -n microservices \
  api-gateway=microservices-cicd-project-api-gateway:v2

# Watch the rollout
kubectl rollout status deployment/api-gateway -n microservices

# Monitor HPA during rollout
kubectl get hpa -n microservices -w
```

### What Happens During Update:

1. **New pod creation** (maxSurge: 1): K8s creates new pod with v2 image
2. **Readiness check**: New pod waits to be ready (readinessProbe)
3. **Traffic shift**: Once ready, traffic shifts to new pod
4. **Old pod termination**: Old pod terminates gracefully (terminationGracePeriodSeconds: 30)
5. **Repeat**: Process repeats for remaining pods
6. **Automatic rollback**: If new pods fail, previous version is restored

### Verify Update

```bash
# Check rollout history
kubectl rollout history deployment/api-gateway -n microservices

# Describe rollout
kubectl describe deployment api-gateway -n microservices

# View pod events
kubectl get events -n microservices --sort-by='.lastTimestamp'
```

### Rollback (if needed)

```bash
# Rollback to previous version
kubectl rollout undo deployment/api-gateway -n microservices

# Rollback to specific revision
kubectl rollout undo deployment/api-gateway -n microservices --to-revision=1
```

## Auto-Scaling in Action

### Monitor Auto-Scaling

```bash
# Watch HPA status
kubectl get hpa -n microservices -w

# Get detailed HPA info
kubectl describe hpa api-gateway-hpa -n microservices
```

### Generate Load (Test Auto-scaling)

```bash
# Terminal 1: Start load generation
kubectl run -i --tty load-generator \
  --rm --image=busybox \
  --restart=Never \
  -- /bin/sh -c "while sleep 0.01; do wget -q -O- http://api-gateway.microservices.svc.cluster.local:3000; done"

# Terminal 2: Watch pods scale up
watch kubectl get pods -n microservices

# Terminal 3: Watch HPA metrics
watch kubectl get hpa -n microservices
```

### Expected Behavior:

```
TIME    REPLICAS   CPU/LIMIT   MEMORY/LIMIT
0m      2          5% / 70%    8% / 80%
1m      2          45% / 70%   15% / 80%
2m      3          25% / 70%   10% / 80%   ← Scale up (CPU > 70%)
3m      4          18% / 70%   8% / 80%
5m30s   4          5% / 70%    7% / 80%    ← Stop load
8m30s   3          3% / 70%    5% / 80%    ← Scale down (after 5m stabilization)
10m     2          2% / 70%    4% / 80%
```

## Useful Commands

### Deployment Management

```bash
# View deployment replicas
kubectl get deploy -n microservices

# Scale manually (HPA will override)
kubectl scale deployment api-gateway -n microservices --replicas=4

# View deployment details
kubectl describe deployment api-gateway -n microservices

# Edit deployment live
kubectl edit deployment api-gateway -n microservices

# Restart deployment
kubectl rollout restart deployment/api-gateway -n microservices
```

### Pod Management

```bash
# View pod logs
kubectl logs -n microservices pod/api-gateway-7e5f1a2d-l2k9j
kubectl logs -n microservices deployment/api-gateway -f  # Tail all replicas

# Execute command in pod
kubectl exec -it -n microservices pod/api-gateway-7e5f1a2d-l2k9j -- /bin/bash

# Port forward to specific pod
kubectl port-forward -n microservices pod/api-gateway-7e5f1a2d-l2k9j 8080:3000

# Resource usage
kubectl top nodes
kubectl top pods -n microservices
```

### Service Management

```bash
# View services
kubectl get svc -n microservices
kubectl describe svc api-gateway -n microservices

# Port forward to service
kubectl port-forward -n microservices svc/api-gateway 8080:3000

# DNS resolution
kubectl run debug --image=busybox --rm -it --restart=Never -- \
  nslookup api-gateway.microservices.svc.cluster.local
```

### Debugging

```bash
# View all events
kubectl get events -n microservices

# Check pod status details
kubectl get pods -n microservices -o wide
kubectl describe pod <pod-name> -n microservices

# View HPA metrics
kubectl describe hpa user-service-hpa -n microservices

# Check resource quotas
kubectl describe resourcequota -n microservices

# Stream logs and tail
kubectl logs -f --since=1h -n microservices deployment/api-gateway
```

### Cleanup

```bash
# Delete entire namespace (all resources)
kubectl delete namespace microservices

# Or use the deploy script
./deploy.sh cleanup

# Stop Minikube (keep cluster state)
minikube stop

# Delete Minikube cluster
minikube delete
```

## Deploy Script Commands

```bash
# Full deployment
./deploy.sh deploy

# Verify deployment status only
./deploy.sh verify

# Test endpoints
./deploy.sh test

# View logs from a service
./deploy.sh logs api-gateway     # or user-service, product-service
./deploy.sh logs api-gateway tail # For tailing

# Open shell into a pod
./deploy.sh shell api-gateway    # or user-service, product-service

# Cleanup all resources
./deploy.sh cleanup
```

## Production Considerations

### For Production Deployment:

1. **Replace Minikube** with a managed Kubernetes service (EKS, GKE, AKS)
2. **Use container registry** (ECR, GCR, ACR) instead of local Docker
3. **Enable ingress** instead of port-forwarding
4. **Configure persistent volumes** with cloud storage (EBS, GCS, Azure Disk)
5. **Add network policies** for security
6. **Use sealed secrets** for sensitive data
7. **Configure RBAC** for access control
8. **Set up monitoring and alerting** (Prometheus + AlertManager)
9. **Use service mesh** (Istio, Linkerd) for advanced traffic management
10. **Implement GitOps** (ArgoCD, Flux) for declarative deployment

## Troubleshooting

### Pods Not Starting

```bash
# Check pod status
kubectl describe pod <pod-name> -n microservices

# Common issues:
# - ImagePullBackOff: Image not found
#   → Rebuild image: docker build -t microservices-cicd-project-user-service:latest ./user-service
#
# - CrashLoopBackOff: Container keeps crashing
#   → Check logs: kubectl logs <pod-name> -n microservices
#
# - Pending: Waiting for resources
#   → Check node capacity: kubectl describe nodes
#   → Check resource requests/limits
```

### HPA Not Scaling

```bash
# Check metrics server
kubectl get deployment metrics-server -n kube-system

# Check HPA events
kubectl describe hpa <hpa-name> -n microservices

# Common issues:
# - Metrics not available: kubectl top pods -n microservices
#   → Wait 1-2 minutes for metrics collection
# - No CPU metrics: Add resources.requests to deployment
```

### High Latency or Timeouts

```bash
# Check service DNS
kubectl run debug --image=busybox --rm -it --restart=Never -- nslookup api-gateway.microservices

# Check network policies
kubectl get networkpolicies -n microservices

# Check pod-to-pod connectivity
kubectl exec -it <pod-name> -n microservices -- curl http://service:port/health
```

## Files Overview

| File | Purpose |
|------|---------|
| `namespace.yaml` | Kubernetes namespace |
| `secrets.yaml` | Database credentials |
| `configmap.yaml` | Application configuration |
| `postgres-pvc.yaml` | Persistent volume claim |
| `postgres-deployment.yaml` | PostgreSQL with resource limits |
| `user-service-deployment.yaml` | User Service with rolling updates |
| `product-service-deployment.yaml` | Product Service with rolling updates |
| `api-gateway-deployment.yaml` | API Gateway with rolling updates |
| `*-service.yaml` | Service definitions |
| `*-hpa.yaml` | Horizontal Pod Autoscalers |
| `pod-disruption-budgets.yaml` | Pod Disruption Budgets |
| `deploy.sh` | Automated deployment script |
| `observability/` | Prometheus, Grafana, ELK stack |

## Best Practices Implemented

✅ **Zero-Downtime Updates**: RollingUpdate with maxUnavailable: 0
✅ **Health Checks**: Liveness and readiness probes
✅ **Resource Management**: Requests and limits for all containers
✅ **Auto-Scaling**: HPA with CPU and memory metrics
✅ **High Availability**: Pod Disruption Budgets
✅ **Graceful Shutdown**: terminationGracePeriodSeconds: 30
✅ **Monitoring**: Prometheus + Grafana + ELK
✅ **Logging**: Centralized logs via Kibana
✅ **Observability**: Metrics scraping for performance tracking

