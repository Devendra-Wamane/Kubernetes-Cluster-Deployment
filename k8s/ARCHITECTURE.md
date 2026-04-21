# Kubernetes Architecture Overview

## System Architecture Diagram

```
┌────────────────────────────────────────────────────────────────────────────────────┐
│                         MINIKUBE KUBERNETES CLUSTER                                │
│                        Namespace: microservices (isolated)                          │
├────────────────────────────────────────────────────────────────────────────────────┤
│                                                                                     │
│  ┌─────────────────────────────────────────────────────────────────────────────┐  │
│  │                        INGRESS LAYER / API GATEWAY                          │  │
│  │                     (NodePort Service: Port 30000)                          │  │
│  │  ┌─────────────────────────────────────────────────────────────────────┐   │  │
│  │  │ API Gateway (api-gateway)                                           │   │  │
│  │  │ ├─ Service Type: NodePort (port 30000)                             │   │  │
│  │  │ ├─ Deployment: 2-5 replicas (auto-scaled by HPA)                   │   │  │
│  │  │ ├─ Rolling Update: maxSurge=1, maxUnavailable=0 (zero-downtime)    │   │  │
│  │  │ ├─ Resources: CPU 100m-500m | Memory 64-256Mi                      │   │  │
│  │  │ ├─ Health Checks: Liveness & Readiness probes                      │   │  │
│  │  │ └─ HPA Triggers: CPU >70% or Memory >80%                           │   │  │
│  │  └─────────────────────────────────────────────────────────────────────┘   │  │
│  └─────────────────────────────────────────────────────────────────────────────┘  │
│                            │                              │                        │
│         ┌──────────────────┴──────────────────┬───────────┴──────────────┐       │
│         ▼                                      ▼                          ▼       │
│  ┌────────────────────────────────┐  ┌──────────────────────────┐  ┌─────────┐   │
│  │   USER SERVICE CLUSTER         │  │ PRODUCT SERVICE CLUSTER  │  │DATABASE │   │
│  │                                │  │                          │  │ LAYER   │   │
│  │  Service Type: ClusterIP       │  │ Service Type: ClusterIP  │  └─────────┘   │
│  │  Port: 3001                    │  │ Port: 3002               │     │          │
│  │                                │  │                          │     │          │
│  │ ┌──────────────┐ ┌──────────┐ │  │┌──────────────┐┌────────┐│     │          │
│  │ │ user-service │ │ user-    │ │  ││product-     ││product-││     │          │
│  │ │ Pod 1        │ │ service  │ │  ││service      ││service ││     │          │
│  │ │ Replica 1    │ │ Pod 2    │ │  ││Pod 1        ││Pod 2   ││     │          │
│  │ │ CPU:100m     │ │ Replica 2│ │  ││Replica 1    ││Replica2││     │          │
│  │ │ Memory:64Mi  │ │ Ready ✓  │ │  ││Ready ✓      ││Ready ✓ ││     │          │
│  │ └──────────────┘ └──────────┘ │  │└──────────────┘└────────┘│     │          │
│  │                                │  │                          │     ▼          │
│  │ ┌──────────────────────────┐   │  │ ┌────────────────────┐   │  ┌─────────┐  │
│  │ │ Calls Production API     │   │  │ │ Calls User Service  │   │  │Database │  │
│  │ │ (PostgreSQL via 5432)    │   │  │ │ (internal DNS)      │   │  │Service  │  │
│  │ └──────────────────────────┘   │  │ └────────────────────┘   │  │Port:5432│  │
│  │                                │  │                          │  │         │  │
│  │ HPA: min=2, max=5              │  │ HPA: min=2, max=5        │  │Postgres │  │
│  │ Scale Triggers:                │  │ Scale Triggers:          │  │Deployment  │
│  │ • CPU > 70%                    │  │ • CPU > 70%              │  │ 1 replica  │
│  │ • Memory > 80%                 │  │ • Memory > 80%           │  │            │
│  │                                │  │                          │  │Resources:  │
│  │ PodDisruptionBudget:           │  │ PodDisruptionBudget:     │  │ CPU: 250m- │
│  │ • minAvailable: 1              │  │ • minAvailable: 1        │  │ 1000m      │
│  └────────────────────────────────┘  │                          │  │ Memory:    │
│                                       └──────────────────────────┘  │ 256-512Mi  │
│                                                                     │            │
│                                       ┌─────────────────────────┐  │ Storage:   │
│                                       │ Persistent Volume (PVC) │  │ 10Gi       │
│                                       │ Mounted at:             │  │            │
│                                       │ /var/lib/postgresql/    │  │ PVC:       │
│                                       │ data                    │  │ postgres-  │
│                                       └─────────────────────────┘  │ pvc        │
│                                                                     └─────────────┘
│
│  ┌──────────────────────────────────────────────────────────────────────────────┐  │
│  │                   CONFIGURATION & SECURITY LAYER                             │  │
│  │                                                                               │  │
│  │ ┌─────────────────────┐ ┌────────────────────┐ ┌─────────────────────────┐   │  │
│  │ │ ConfigMaps          │ │ Secrets            │ │ init-configmap          │   │  │
│  │ │ ├─ POSTGRES_HOST    │ │ ├─ POSTGRES_DB     │ │ ├─ Database init.sql    │   │  │
│  │ │ ├─ POSTGRES_PORT    │ │ ├─ POSTGRES_USER   │ │ └─ Schema creation      │   │  │
│  │ │ ├─ USER_SERVICE_URL │ │ └─ POSTGRES_PW     │ └─────────────────────────┘   │  │
│  │ │ └─ PRODUCT_SVC_URL  │ └────────────────────┘                               │  │
│  │ └─────────────────────┘                                                       │  │
│  └──────────────────────────────────────────────────────────────────────────────┘  │
│
│  ┌──────────────────────────────────────────────────────────────────────────────┐  │
│  │               OBSERVABILITY & MONITORING STACK                               │  │
│  │                                                                               │  │
│  │ ┌──────────────────┐ ┌──────────────────┐ ┌────────────────────────┐        │  │
│  │ │ Prometheus       │ │ Grafana          │ │ ELK Stack              │        │  │
│  │ │ ├─ Metrics       │ │ ├─ Dashboards    │ │ ├─ Elasticsearch       │        │  │
│  │ │ │  collection    │ │ ├─ Visualization │ │ │  (logs storage)      │        │  │
│  │ │ └─ Scrapes       │ │ ├─ Alerting      │ │ ├─ Logstash            │        │  │
│  │ │    every 30s     │ │ └─ Port: 30300   │ │ │  (log processing)    │        │  │
│  │ │                  │ │                  │ │ ├─ Kibana              │        │  │
│  │ │ Port: 30090      │ │                  │ │ │  (log visualization) │        │  │
│  │ │                  │ │                  │ │ └─ Filebeat (DaemonSet)        │  │
│  │ │                  │ │                  │ │    Ships container logs        │  │
│  │ └──────────────────┘ └──────────────────┘ └────────────────────────┘        │  │
│  └──────────────────────────────────────────────────────────────────────────────┘  │
│
└────────────────────────────────────────────────────────────────────────────────────┘
```

## Traffic Flow

```
User Request
    │
    ▼
┌─────────────────────────────────────────┐
│  API Gateway Pod (one of 2-5)          │
│  ├─ Health: /health                     │
│  ├─ Users:   /users (proxies to US)    │
│  └─ Products: /products/:id (PS + enrichment)
└─────────────────────────────────────────┘
    │
    ├──────────────────┬─────────────────────┐
    │                  │                     │
    ▼                  ▼                     ▼
┌──────────────┐  ┌──────────────────┐  ┌──────────────────┐
│ User Service │  │ Product Service  │  │ Direct Response  │
│  (ClusterIP) │  │  (ClusterIP)     │  │                  │
│  Port: 3001  │  │   Port: 3002     │  │ (Health checks)  │
└──────────────┘  └──────────────────┘  └──────────────────┘
    │                  │
    │                  │
    ▼                  ▼
┌─────────────────────────────────────────┐
│      PostgreSQL Database                │
│      (ClusterIP Service: 5432)          │
│      - User data queries                │
│      - Product data queries             │
│      - Persistent storage (PVC)         │
└─────────────────────────────────────────┘

Service Discovery: Kubernetes DNS
  user-service.microservices.svc.cluster.local:3001
  product-service.microservices.svc.cluster.local:3002
  api-gateway.microservices.svc.cluster.local:3000
```

## Rolling Update Process (Zero-Downtime)

```
INITIAL STATE (2 replicas, version v1)
┌──────────────────────────────────────┐
│ Pod 1 (api-gateway:v1) ✓ Ready       │ ) -> Service
│ Pod 2 (api-gateway:v1) ✓ Ready       │ ) sends traffic
└──────────────────────────────────────┘

STEP 1: Create new pod (maxSurge=1)
┌──────────────────────────────────────┐
│ Pod 1 (api-gateway:v1) ✓ Ready       │ ) -> Service
│ Pod 2 (api-gateway:v1) ✓ Ready       │ ) sends traffic
│ Pod 3 (api-gateway:v2) ⏳ Starting   │
└──────────────────────────────────────┘

STEP 2: New pod becomes ready
┌──────────────────────────────────────┐
│ Pod 1 (api-gateway:v1) ✓ Ready       │ ) -> Service
│ Pod 2 (api-gateway:v1) ✓ Ready       │ ) sends traffic
│ Pod 3 (api-gateway:v2) ✓ Ready       │ )
└──────────────────────────────────────┘

STEP 3: Shift traffic to new pod
┌──────────────────────────────────────┐
│ Pod 1 (api-gateway:v1) ✓ Ready       │ -> Service
│ Pod 2 (api-gateway:v1) ✓ Ready       │ ) sends traffic (now 3 pods)
│ Pod 3 (api-gateway:v2) ✓ Ready       │ )
└──────────────────────────────────────┘

STEP 4: Terminate first old pod
┌──────────────────────────────────────┐
│ Pod 1 (api-gateway:v1) 🔄 Terminating│ (graceful: 30 sec)
│ Pod 2 (api-gateway:v1) ✓ Ready       │ ) -> Service
│ Pod 3 (api-gateway:v2) ✓ Ready       │ ) sends traffic (2 pods)
└──────────────────────────────────────┘

STEP 5: Create replacement pod
┌──────────────────────────────────────┐
│ Pod 2 (api-gateway:v1) ✓ Ready       │ ) -> Service
│ Pod 3 (api-gateway:v2) ✓ Ready       │ ) sends traffic
│ Pod 4 (api-gateway:v2) ⏳ Starting   │
└──────────────────────────────────────┘

STEP 6: All pods updated
┌──────────────────────────────────────┐
│ Pod 3 (api-gateway:v2) ✓ Ready       │ ) -> Service
│ Pod 4 (api-gateway:v2) ✓ Ready       │ ) sends traffic
└──────────────────────────────────────┘

Result: 0 request failures, 100% availability!
```

## Auto-Scaling Process

```
BASELINE (2 replicas)
CPU: 5%  │▁▁▁▁▁▁▁▁▁▁│ (no load)
REP: 2   └──────────┘

LOAD APPLIED (threshold: 70%)
CPU: 60% │▂▂▂▂▂▂▂▂▂▂│
REP: 2   └──────────┘

SCALE UP TRIGGERED (CPU > 70%)
CPU: 50% │▂▂▂▂▂▂▂▂▂▂│
REP: 3   └──────────┘ (new pod provisioned in ~60s)

LOAD CONTINUES
CPU: 45% │▂▂▂▂▂▂▂▂▂▂│ (distributed across 3 pods)
REP: 3   └──────────┘

MORE LOAD APPLIED
CPU: 75% │▃▃▃▃▃▃▃▃▃▃│
REP: 3   └──────────┘

SCALE UP AGAIN (CPU still > 70%)
CPU: 40% │▂▂▂▂▂▂▂▂▂▂│
REP: 4   └──────────┘ (100% increase per 30s)

STABILIZED
CPU: 25% │▁▂▁▂▁▂▁▂▁▂│ (equilibrium)
REP: 4   └──────────┘

LOAD REMOVED
CPU: 5%  │▁▁▁▁▁▁▁▁▁▁│
REP: 4   └──────────┘ (waiting 300s before scale-down)

SCALE DOWN STABILIZATION (300 sec)
CPU: 3%  │▁▁▁▁▁▁▁▁▁▁│
REP: 4   └──────────┘ ⏳ (4:50-5:00)

SCALE DOWN TRIGGERED (CPU < 70% for stabilization window)
CPU: 3%  │▁▁▁▁▁▁▁▁▁▁│
REP: 3   └──────────┘ (50% reduction: 4 -> 3)

CONTINUED SCALE DOWN
CPU: 2%  │▁▁▁▁▁▁▁▁▁▁│
REP: 2   └──────────┘ (back to minimum: 2 replicas)

BASELINE RECOVERED
CPU: 2%  │▁▁▁▁▁▁▁▁▁▁│
REP: 2   └──────────┘
```

## Health Check Timeline

```
POD LIFECYCLE
│
├─ 0s: Container started
│
├─ 5s: Readiness probe begins
│     (determines if ready to receive traffic)
│     GET /health -> 503 (warming up)
│
├─ 8s: Application ready
│     GET /health -> 200 (OK)
│     Pod added to Service load balancer
│
├─ 15s: Liveness probe begins
│       (ensures pod is still alive)
│       GET /health -> 200 (OK)
│
├─ Continuous: Every 10s liveness checks
│             Every 5s readiness checks
│
└─ On pod termination:
   ├─ SIGTERM signal sent
   ├─ 30-second grace period (terminationGracePeriodSeconds)
   │  (time to gracefully shutdown)
   └─ SIGKILL forced if not stopped
```

## Resource Allocation

```
┌─────────────────────────────────────────────────────────────┐
│ Minikube Cluster Resources                                  │
│ ├─ CPUs: 4                                                  │
│ ├─ Memory: 8GB                                              │
│ └─ Storage: Varies                                          │
└─────────────────────────────────────────────────────────────┘
                          │
         ┌────────────────┼────────────────┐
         │                │                │
         ▼                ▼                ▼
┌──────────────┐  ┌──────────────┐  ┌──────────────────┐
│  System      │  │  Services    │  │  Database        │
│  Pods        │  │  (2-5 × 3)   │  │  (PostgreSQL)    │
│              │  │              │  │                  │
│ k8s-core     │  │ API Gateway: │  │ Storage:         │
│ services     │  │ CPU: 500m×5  │  │ CPU: 1000m       │
│              │  │ Memory: 256Mi│  │ Memory: 512Mi    │
│ Total: ~1CPU │  │ = 2.5 CPUs   │  │ = 1.5 CPUs       │
│ + 1GB RAM    │  │              │  │                  │
│              │  │ User Service │  │ Total: ~2CPUs    │
│              │  │ Product Svc: │  │ + 1GB            │
│              │  │ Similar      │  │                  │
│              │  │              │  │                  │
│              │  │ Total: ~3CPU │  │                  │
│              │  │ + 2-3GB      │  │                  │
└──────────────┘  └──────────────┘  └──────────────────┘
```

## Deployment Strategy Summary

| Feature | Configuration | Benefit |
|---------|---------------|---------|
| **Strategy** | RollingUpdate | Gradual deployment, easy rollback |
| **maxSurge** | 1 | Only 1 extra pod during update |
| **maxUnavailable** | 0 | Zero downtime (all pods always available) |
| **minReadySeconds** | 10 | Pod must be stable before serving |
| **terminationGracePeriodSeconds** | 30 | Time for graceful shutdown |
| **minAvailable (PDB)** | 1 | At least 1 replica always running |
| **HPA minReplicas** | 2 | Minimum 2 for high availability |
| **HPA maxReplicas** | 5 | Max 5 to control costs |
| **CPU Threshold** | 70% | Scale up at 70% utilization |
| **Memory Threshold** | 80% | Scale up at 80% utilization |
| **Scale-up Delay** | 60s | Immediate scale-up |
| **Scale-down Delay** | 300s | Conservative scale-down (5 minutes) |

## Command Quick Reference

```bash
# Deployment commands
kubectl get hpa -n microservices -w           # Watch autoscaling
kubectl rollout status deployment/api-gateway # Monitor update
kubectl describe deployment api-gateway       # Check configuration
kubectl scale deployment --all -n microservices --replicas=2  # Manual scale

# Monitoring
kubectl top pods -n microservices             # Resource usage
kubectl logs deployment/api-gateway -f        # Stream logs
kubectl get events -n microservices           # View events

# Debugging
kubectl describe pod <pod-name> -n microservices  # Pod details
kubectl exec -it pod/<pod> -n microservices -- bash  # Shell access
```

