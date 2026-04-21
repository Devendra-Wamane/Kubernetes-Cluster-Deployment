# Step 6: Monitoring and Logging (Production-Like)

This folder adds observability to the microservices cluster:

- Prometheus (metrics collection)
- Grafana (dashboards)
- ELK stack (Elasticsearch, Logstash, Kibana)
- Filebeat (node-level log shipper)

## Deploy

From project root:

```bash
kubectl apply -k k8s
```

## Verify workloads

```bash
kubectl get pods -n microservices
kubectl get svc -n microservices
```

Expected observability pods/services:

- `prometheus`
- `grafana`
- `elasticsearch`
- `logstash`
- `kibana`
- `filebeat` (DaemonSet pod per node)

## Access UIs

Use port-forward locally:

```bash
kubectl -n microservices port-forward svc/prometheus 9090:9090
kubectl -n microservices port-forward svc/grafana 3001:3000
kubectl -n microservices port-forward svc/kibana 5601:5601
```

Then open:

- Prometheus: http://localhost:9090
- Grafana: http://localhost:3001
- Kibana: http://localhost:5601

Grafana default credentials:

- user: `admin`
- password: `admin123`

## Prometheus targets

Prometheus scrapes:

- `user-service:3001/metrics`
- `product-service:3002/metrics`
- `api-gateway:3000/metrics`

## Logs flow

Container stdout/stderr logs -> Filebeat (DaemonSet) -> Logstash -> Elasticsearch -> Kibana

## Kibana quick start

1. Open Kibana.
2. Go to **Stack Management > Data Views**.
3. Create data view: `microservices-logs-*`.
4. Open **Discover** to view logs.
