# Testing Guide: Auto-Scaling and Zero-Downtime Deployments

This guide provides practical scenarios to test the Kubernetes cluster's auto-scaling and rolling update capabilities.

## Part 1: Auto-Scaling Testing

### Scenario: CPU-Based Auto-Scaling

**Objective**: Generate high CPU load and observe pods scaling up automatically.

#### Step 1: Baseline Monitoring

```bash
# Terminal 1: Watch HPA metrics
kubectl get hpa -n microservices -w

# Expected output:
# NAME                 REFERENCE                      TARGETS           MINPODS  MAXPODS  REPLICAS
# api-gateway-hpa      Deployment/api-gateway         5%/70%, 8%/80%    2        5        2
# product-service-hpa  Deployment/product-service     3%/70%, 6%/80%    2        5        2
# user-service-hpa     Deployment/user-service        4%/70%, 7%/80%    2        5        2
```

#### Step 2: Generate Load

```bash
# Terminal 2: Create load generator pod
kubectl run -i --tty load-generator \
  --rm --image=busybox \
  --restart=Never \
  -n microservices \
  -- /bin/sh -c "while sleep 0.01; do wget -q -O- http://api-gateway.microservices.svc.cluster.local:3000/health; done"
```

#### Step 3: Monitor Scaling

```bash
# Terminal 3: Watch pod creation
watch kubectl get pods -n microservices

# Terminal 4: Monitor CPU usage
watch kubectl top pods -n microservices

# Expected timeline:
# 0m00s: Initial - 2 replicas, 5% CPU
# 0m30s: Load applied - CPU rises to 45-60%
# 1m00s: HPA triggers - Scales to 3 replicas (CPU > 70% threshold)
# 2m00s: Still under load - May scale to 4 if CPU remains high
# 3m00s: Stabilized - 4 replicas at ~25% CPU each
```

#### Step 4: Stop Load

```bash
# Cancel the load generator (Ctrl+C in Terminal 2)
# Then watch scale-down

# Expected timeline after load stops:
# 5m00s: Load removed - CPU drops to 5-10%
# 8m00s: Stabilization complete (300s stabilization window)
# 8m30s: HPA triggers scale-down - Back to 3 replicas (50% reduction)
# 10m00s: Back to baseline - 2 replicas
```

### Scenario: Memory-Based Auto-Scaling

If your application is memory-intensive, similar monitoring applies to memory usage.

```bash
# Check memory targets
kubectl get hpa product-service-hpa -n microservices -o yaml | grep -A5 "memory"

# Monitor memory usage
watch kubectl top pods -n microservices --containers
```

---

## Part 2: Rolling Update Testing (Zero-Downtime Deployment)

### Scenario: Deploy New Version Without Downtime

**Objective**: Update API Gateway and verify zero service disruption.

#### Step 1: Verify Current State

```bash
# Terminal 1: Get current image version
kubectl get deployment api-gateway -n microservices -o jsonpath='{.spec.template.spec.containers[0].image}'
# Output: microservices-cicd-project-api-gateway:latest

# Get all replicas and their status
kubectl get pods -n microservices -l app=api-gateway -o wide
```

#### Step 2: Start Continuous Health Checks

```bash
# Terminal 2: Monitor service availability during update
while true; do
  TIMESTAMP=$(date '+%H:%M:%S')
  STATUS=$(kubectl port-forward -n microservices svc/api-gateway 8080:3000 &>/dev/null && \
    curl -s -w "%{http_code}" -o /dev/null http://localhost:8080/health || echo "000")
  echo "[$TIMESTAMP] API Gateway Health: $STATUS"
  sleep 1
done
```

#### Step 3: Start Continuous Request Monitoring

```bash
# Terminal 3: Track requests during rollout
kubectl run -i --tty request-monitor \
  --rm --image=curlimages/curl \
  --restart=Never \
  -n microservices \
  -- /bin/sh -c "while true; do echo \"[$(date +'%H:%M:%S')] $(curl -s http://api-gateway.microservices.svc.cluster.local:3000/health)\"; sleep 1; done"
```

#### Step 4: Trigger Rolling Update

```bash
# Terminal 4: Update the image (simulating new build)
# First, let's simulate a new image tag
# docker build -t microservices-cicd-project-api-gateway:v2 ./api-gateway
# (For testing, we'll use the same image with a new tag)

# Trigger the update (in real scenario, this would be a different image)
kubectl set image deployment/api-gateway \
  -n microservices \
  api-gateway=microservices-cicd-project-api-gateway:v2 \
  --record

# Or if the image doesn't exist, you can update the tag to trigger a restart:
kubectl patch deployment api-gateway \
  -n microservices \
  -p "{\"spec\":{\"template\":{\"metadata\":{\"annotations\":{\"updated-at\":\"$(date +%s)\"}}}}}"
```

#### Step 5: Monitor Rollout Progress

```bash
# Terminal 5: Watch rollout status
kubectl rollout status deployment/api-gateway -n microservices -w

# Expected output:
# Waiting for deployment "api-gateway" rollout to finish: 1 old replicas, 1 new replicas, 0 ready...
# Waiting for deployment "api-gateway" rollout to finish: 1 old replicas, 1 new replicas, 1 ready...
# Waiting for deployment "api-gateway" rollout to finish: 0 old replicas, 1 new replicas, 1 ready...
# Waiting for deployment "api-gateway" rollout to finish: 0 old replicas, 2 new replicas, 1 ready...
# Waiting for deployment "api-gateway" rollout to finish: 0 old replicas, 2 new replicas, 2 ready...
# deployment "api-gateway" successfully rolled out
```

#### Step 6: Verify Pod Events During Rollout

```bash
# Terminal 6: Watch pod events in detail
kubectl get events -n microservices --sort-by='.lastTimestamp' -w | grep api-gateway

# Expected events:
# Pod created (new version)
# Pod scheduled
# Container starting
# Container started
# Pod ready
# (traffic shifts to new pod)
# Old pod terminating
# Pod terminated
```

#### Step 7: Analysis

After the rollout completes, verify:

```bash
# Check rollout history
kubectl rollout history deployment/api-gateway -n microservices

# Get rollout details
kubectl describe deployment api-gateway -n microservices | grep -A10 "Replicas:"

# Verify all pods are new version
kubectl get pods -n microservices -l app=api-gateway -o custom-columns=NAME:.metadata.name,IMAGE:.spec.containers[0].image

# Check pod restart counts (should be 0 for successful rollout)
kubectl get pods -n microservices -l app=api-gateway -o custom-columns=NAME:.metadata.name,RESTARTS:.status.containerStatuses[0].restartCount
```

---

## Part 3: Failure Scenarios

### Scenario 1: Unhealthy Pod Recovery

**Objective**: Verify that unhealthy pods are restarted automatically.

#### Setup

```bash
# Terminal 1: Get a pod name
POD=$(kubectl get pods -n microservices -l app=api-gateway -o jsonpath='{.items[0].metadata.name}')
echo "Testing pod: $POD"

# Terminal 2: Watch pod restarts
watch kubectl get pods -n microservices -l app=api-gateway
```

#### Trigger Failure

```bash
# Kill the process inside the pod (simulating a crash)
kubectl exec -n microservices $POD -- kill -9 1

# Watch Container restart automatically:
# - Pod will show "0/1" ready briefly
# - RESTARTS count increases
# - Pod becomes ready again ("1/1")
```

### Scenario 2: Rolling Update with Pod Disruption Budget

**Objective**: Verify that PDB prevents service disruption.

#### Test PDB

```bash
# Check PDB status
kubectl get pdb -n microservices

# Try to evict pods manually (PDB will prevent it)
kubectl delete pod -l app=api-gateway -n microservices --grace-period=0 --force

# Result: At least 1 pod will be protected by PDB
# You should see "unable to delete" error or pod immediately recreated
```

---

## Part 4: Resource Limit Testing

### Scenario: Memory Limit Enforcement

**Objective**: Verify that pods respecting memory limits.

```bash
# Check resource usage vs limits
kubectl get pods -n microservices -o custom-columns=NAME:.metadata.name,LIMITS:.spec.containers[0].resources.limits.memory

# Monitor actual memory usage
kubectl top pods -n microservices

# Generate memory load (application-specific testing)
# Each service should not exceed its memory limit (256Mi for services, 512Mi for DB)
```

---

## Part 5: Multi-Service Load Scenario

### Complex Scenario: Coordinated Scaling

**Objective**: Test multiple services scaling simultaneously.

#### Setup

```bash
# Terminal 1: Watch all services
watch kubectl get hpa,pods -n microservices

# Terminal 2: Generate load on API Gateway
kubectl run api-load \
  --rm -i --tty \
  --image=busybox \
  --restart=Never \
  -n microservices \
  -- /bin/sh -c "while sleep 0.001; do wget -q -O- http://api-gateway.microservices.svc.cluster.local:3000/products/1; done"
```

#### Expected Cascade:

```
Time    API Gateway   User Service   Product Service   Reason
------  -----------   -----------    ---------------   ------
0m00s   2 pods        2 pods         2 pods            Baseline
1m30s   3 pods        2 pods         2 pods            API gateway takes load
2m00s   4 pods        3 pods         3 pods            Services responding to API gateway load
2m30s   4 pods        4 pods         4 pods            Cascading scale-up
3m00s   4 pods        4 pods         4 pods            Stabilized
```

---

## Part 6: Comprehensive Testing Checklist

### Before Testing

- [ ] Minikube running with metrics-server: `kubectl get deployment metrics-server -n kube-system`
- [ ] All pods healthy: `kubectl get pods -n microservices`
- [ ] All HPAs active: `kubectl get hpa -n microservices`
- [ ] Services accessible: `kubectl port-forward -n microservices svc/api-gateway 8080:3000`

### Auto-Scaling Tests

- [ ] CPU-based scaling up (load → scale up)
- [ ] CPU-based scaling down (remove load → scale down)
- [ ] Memory-based scaling (if applicable)
- [ ] HPA respects min/max replicas
- [ ] Scale-down stabilization window (wait 5min before scaling down)
- [ ] Scale-up immediate response (within 1-2min)

### Rolling Update Tests

- [ ] Zero downtime during update (health checks remain 200)
- [ ] Requests don't fail during rollout
- [ ] Old pods terminate gracefully
- [ ] New pods become ready before receiving traffic
- [ ] Rollback works if needed: `kubectl rollout undo deployment/api-gateway -n microservices`

### Pod Disruption Tests

- [ ] PDB prevents removing all pods: `kubectl describe pdb -n microservices`
- [ ] At least 1 pod always available during operations

### Resource Management Tests

- [ ] Pods don't exceed memory limits
- [ ] CPU requests satisfied by HPA scaling
- [ ] Resource metrics available: `kubectl top pods -n microservices`

### Monitoring Tests

- [ ] Prometheus scrapes metrics: Check http://localhost:30090/targets
- [ ] Grafana dashboard shows metrics: http://localhost:30300
- [ ] Kibana shows logs: http://localhost:30601

---

## Performance Metrics to Track

```bash
# Get CPU and memory usage
kubectl top pods -n microservices --sort-by=cpu
kubectl top pods -n microservices --sort-by=memory

# Get HPA metrics
kubectl get hpa -n microservices -o wide

# Check pod age (for debugging OOMKilled, CrashLoopBackOff)
kubectl get pods -n microservices -o custom-columns=NAME:.metadata.name,AGE:.metadata.creationTimestamp,READY:.status.conditions[?(@.type=="Ready")].status
```

---

## Cleanup After Testing

```bash
# Delete load generators
kubectl delete pod --all -n microservices --ignore-not-found=true

# Reset deployments to initial state (2 replicas)
kubectl scale deployment --all -n microservices --replicas=2

# Or full cleanup
kubectl delete namespace microservices
```

---

## Common Issues During Testing

| Issue | Cause | Solution |
|-------|-------|----------|
| HPA shows `<unknown>` for metrics | Metrics server not running | `kubectl get deployment metrics-server -n kube-system` |
| Pods not scaling | CPU not reaching 70% threshold | Increase load generation |
| Slow scale-up | Stabilization window in progress | Wait for period or adjust behavior settings |
| Update never completes | New pod failing readiness probe | Check logs: `kubectl logs <pod> -n microservices` |
| Pod stuck in Pending | Insufficient resources | `kubectl describe node` and check limits |

