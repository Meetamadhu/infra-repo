# Monitoring Setup Guide

## Overview

This guide covers setting up monitoring for the AI Task Processing Platform using Prometheus, Grafana, and Loki.

## Components

- **Prometheus**: Metrics collection and storage
- **Grafana**: Visualization and dashboards
- **Loki**: Log aggregation
- **Alertmanager**: Alert routing and management

## Local Development Monitoring

### Quick Start with Docker Compose

Add to `docker-compose.yml`:

```yaml
prometheus:
  image: prom/prometheus:latest
  ports:
    - "9090:9090"
  volumes:
    - ./monitoring/prometheus.yml:/etc/prometheus/prometheus.yml
    - prometheus_data:/prometheus
  command:
    - '--config.file=/etc/prometheus/prometheus.yml'
    - '--storage.tsdb.path=/prometheus'
  networks:
    - ai-task-processor-network

grafana:
  image: grafana/grafana:latest
  ports:
    - "3001:3000"
  environment:
    - GF_SECURITY_ADMIN_PASSWORD=admin
  volumes:
    - grafana_data:/var/lib/grafana
    - ./monitoring/grafana/dashboards:/etc/grafana/provisioning/dashboards
    - ./monitoring/grafana/datasources:/etc/grafana/provisioning/datasources
  depends_on:
    - prometheus
  networks:
    - ai-task-processor-network

loki:
  image: grafana/loki:latest
  ports:
    - "3100:3100"
  volumes:
    - ./monitoring/loki-config.yml:/etc/loki/local-config.yaml
  command: -config.file=/etc/loki/local-config.yaml
  networks:
    - ai-task-processor-network

volumes:
  prometheus_data:
  grafana_data:
```

### Prometheus Configuration

Create `monitoring/prometheus.yml`:

```yaml
global:
  scrape_interval: 15s
  evaluation_interval: 15s
  external_labels:
    monitor: 'ai-task-processor'

scrape_configs:
  - job_name: 'backend'
    static_configs:
      - targets: ['localhost:5000']
    metrics_path: '/metrics'
    scrape_interval: 10s

  - job_name: 'kubernetes'
    kubernetes_sd_configs:
      - role: pod
        namespaces:
          names:
            - ai-task-processor

  - job_name: 'mongodb'
    static_configs:
      - targets: ['localhost:27017']

  - job_name: 'redis'
    static_configs:
      - targets: ['localhost:6379']
```

### Loki Configuration

Create `monitoring/loki-config.yml`:

```yaml
auth_enabled: false

ingester:
  chunk_idle_period: 3m
  max_chunk_age: 1h
  max_streams_per_user: 10000
  chunk_encoding: gzip

limits_config:
  enforce_metric_name: false
  reject_old_samples: true
  reject_old_samples_max_age: 168h

schema_config:
  configs:
    - from: 2024-01-01
      store: boltdb-shipper
      object_store: filesystem
      schema:
        version: v11
        index:
          prefix: index_
          period: 24h

server:
  http_listen_port: 3100
  log_level: info
```

### Access Monitoring UIs

- **Prometheus**: http://localhost:9090
- **Grafana**: http://localhost:3001 (admin/admin)

## Kubernetes Monitoring Setup

### Install Prometheus Operator

```bash
# Add Prometheus Helm repo
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update

# Install Prometheus stack
helm install prometheus prometheus-community/kube-prometheus-stack \
  -n monitoring --create-namespace
```

### Monitoring ServiceMonitor

Create `monitoring/servicemonitor.yaml`:

```yaml
apiVersion: monitoring.coreos.com/v1
kind: ServiceMonitor
metadata:
  name: ai-task-processor
  namespace: ai-task-processor
spec:
  selector:
    matchLabels:
      app: backend
  endpoints:
  - port: http
    path: /metrics
    interval: 30s
```

### PrometheusRule for Alerts

Create `monitoring/prometheusrule.yaml`:

```yaml
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: ai-task-processor
  namespace: ai-task-processor
spec:
  groups:
  - name: ai-task-processor.rules
    interval: 30s
    rules:
    - alert: HighErrorRate
      expr: |
        (sum(rate(http_request_duration_seconds_bucket{le="4"}[5m])) by (job)) / 
        (sum(rate(http_request_duration_seconds_count[5m])) by (job)) < 0.95
      for: 5m
      annotations:
        summary: "High error rate detected"
        description: "Error rate is {{ $value | humanizePercentage }}"

    - alert: HighMemoryUsage
      expr: container_memory_usage_bytes / 1024 / 1024 > 500
      for: 2m
      annotations:
        summary: "High memory usage"
        description: "Memory usage: {{ $value }}MB"

    - alert: WorkerQueueBacklog
      expr: redis_llen_bytes{key="task_queue"} > 1000
      for: 5m
      annotations:
        summary: "Task queue backlog detected"
        description: "{{ $value }} tasks pending"

    - alert: DatabaseConnectionError
      expr: rate(mongo_connections_failed_total[5m]) > 0
      for: 1m
      annotations:
        summary: "Database connection errors"

    - alert: PodCrashLooping
      expr: rate(kube_pod_container_status_restarts_total[15m]) > 0.1
      annotations:
        summary: "Pod crash looping"
```

## Key Metrics to Monitor

### Application Metrics

```promql
# Request duration
histogram_quantile(0.95, rate(http_request_duration_seconds_bucket[5m]))

# Error rate
rate(http_request_total{status=~"5.."}[5m])

# Task processing time
histogram_quantile(0.95, rate(task_processing_duration_seconds_bucket[5m]))

# Queue size
redis_llen_bytes{key="task_queue"}

# Worker utilization
rate(task_processed_total[5m])
```

### Infrastructure Metrics

```promql
# Pod CPU usage
sum(rate(container_cpu_usage_seconds_total[5m])) by (pod_name)

# Pod memory usage
sum(container_memory_usage_bytes) by (pod_name) / 1024 / 1024

# Network I/O
sum(rate(container_network_transmit_bytes_total[5m])) by (pod_name)

# Disk I/O
sum(rate(container_fs_write_seconds_total[5m])) by (device)
```

### Database Metrics

```promql
# MongoDB connection pool
mongodb_connections{state="current"}

# MongoDB operation duration
mongodb_operation_latency_seconds

# Redis memory usage
redis_memory_used_bytes / 1024 / 1024

# Redis operations per second
rate(redis_commands_processed_total[1m])
```

## Grafana Dashboards

### Create Custom Dashboard

1. Go to Grafana: http://localhost:3001
2. Add Data Source: Prometheus (http://prometheus:9090)
3. Create New Dashboard
4. Add Panels with queries:

**Request Rate Panel**:
```promql
rate(http_request_total[5m])
```

**Error Rate Panel**:
```promql
rate(http_request_total{status=~"5.."}[5m]) / rate(http_request_total[5m])
```

**Task Processing Time Panel**:
```promql
histogram_quantile(0.95, rate(task_processing_duration_seconds_bucket[5m]))
```

**Worker Count Panel**:
```promql
count(kube_pod_labels{label_app="worker"})
```

**Memory Usage Panel**:
```promql
sum(container_memory_usage_bytes{pod_namespace="ai-task-processor"}) / 1024 / 1024 / 1024
```

## Alerting

### Alert Channels

Configure in Alertmanager:

```yaml
global:
  resolve_timeout: 5m

route:
  receiver: 'team-alerts'
  routes:
    - match:
        severity: critical
      receiver: 'critical-alerts'
      continue: true

receivers:
  - name: 'team-alerts'
    slack_configs:
      - api_url: 'YOUR_SLACK_WEBHOOK_URL'
        channel: '#alerts'
        title: 'Alert: {{ .GroupLabels.alertname }}'

  - name: 'critical-alerts'
    email_configs:
      - to: 'devops@example.com'
        from: 'alerts@example.com'
        smarthost: 'smtp.example.com:587'
```

### Alert Examples

**High Error Rate**:
- Threshold: Error rate > 5% for 5 minutes
- Action: Page on-call engineer, auto-rollback

**Memory Leak Detection**:
- Threshold: Memory growth > 100MB/hour
- Action: Restart pod, investigate

**Queue Backlog**:
- Threshold: Queue size > 1000 tasks
- Action: Scale workers up

**Database Connection Issues**:
- Threshold: Connection failures > 0
- Action: Alert immediately

## Logging with Loki

### Add Log Parser to Backend

```javascript
// backend/src/logging.js
const pino = require('pino');

const logger = pino({
  transport: {
    target: 'pino-loki',
    options: {
      host: process.env.LOKI_HOST || 'localhost',
      port: process.env.LOKI_PORT || 3100,
      labels: {
        app: 'ai-task-processor',
        service: 'backend',
        environment: process.env.NODE_ENV
      }
    }
  }
});

module.exports = logger;
```

### Loki Query Examples

```logql
# All backend logs
{app="ai-task-processor", service="backend"}

# Error logs
{app="ai-task-processor"} | json | level="error"

# Specific service
{app="ai-task-processor", service="worker"}

# Pattern matching
{app="ai-task-processor"} |= "Failed to process task"

# Rate of errors
rate({app="ai-task-processor"} | json | level="error" [5m])
```

## Performance Baseline

Expected metrics for healthy system:

| Metric | Expected Value | Warning | Critical |
|--------|---------------|----|----------|
| P95 Request Latency | < 100ms | > 200ms | > 500ms |
| Error Rate | < 0.1% | > 1% | > 5% |
| CPU Usage | 20-30% | > 60% | > 80% |
| Memory Usage | 300-400MB | > 700MB | > 900MB |
| Task Processing Time | 2-5s | > 10s | > 30s |
| Queue Depth | < 10 | > 100 | > 1000 |

## Monitoring Checklist

- [ ] Prometheus scraping metrics
- [ ] Grafana dashboards created
- [ ] Alert rules configured
- [ ] Slack/Email channels integrated
- [ ] Log aggregation working
- [ ] Baseline metrics established
- [ ] Runbooks documented
- [ ] On-call rotation configured

## Troubleshooting

### Prometheus not scraping

```bash
# Check targets
curl http://localhost:9090/api/v1/targets

# Check config
curl http://localhost:9090/api/v1/query?query=up
```

### Grafana data source issues

```bash
# Test Prometheus connectivity
curl http://prometheus:9090/-/healthy

# Check data source in UI
Data Sources → Prometheus → Test
```

### Missing metrics

```bash
# Check metric names
curl 'http://localhost:9090/api/v1/label/__name__/values'

# Query specific metric
curl 'http://localhost:9090/api/v1/query?query=http_request_total'
```

## References

- [Prometheus Documentation](https://prometheus.io/docs/)
- [Grafana Documentation](https://grafana.com/docs/)
- [Loki Documentation](https://grafana.com/docs/loki/latest/)
- [PromQL Cheat Sheet](https://promlabs.com/blog/2020/06/18/the-promql-cheat-sheet/)
