# AI Task Processing Platform - Infrastructure Repository

Kubernetes manifests and infrastructure-as-code for deploying the AI Task Processing Platform with Argo CD.

## Repository Structure

```
.
├── k8s/                          # Kubernetes manifests (Kustomize base)
│   ├── kustomization.yaml       # Image names/tags — CI bumps tags on main
│   ├── namespace.yaml           # Namespace definition
│   ├── configmap.yaml           # Non-sensitive configuration
│   ├── secret.example.yaml      # JWT Secret template only (do not apply with real values committed)
│   ├── mongodb-statefulset.yaml # MongoDB database
│   ├── redis-statefulset.yaml   # Redis queue
│   ├── backend-deployment.yaml  # API server
│   ├── frontend-deployment.yaml # Web frontend
│   └── worker-deployment.yaml   # Background workers + HPA
├── argocd/
│   └── application.yaml         # Argo CD Application manifest
├── scripts/
│   ├── install-argo-cd.sh      # Argo CD installation script
│   └── setup-ingress.sh        # Ingress controller setup
└── README.md
```

## Prerequisites

- Kubernetes 1.24+ (k3s, kubeadm, EKS, GKE, or any other distribution)
- kubectl configured to access your cluster
- Helm 3+ (for some installations)
- Argo CD (will be installed via scripts)
- cert-manager (for HTTPS)
- NGINX Ingress Controller

## Quick Start

### 1. Prerequisites Setup

#### Install Kubernetes (if using k3s):
```bash
# Single node k3s cluster
curl -sfL https://get.k3s.io | sh -

# Verify cluster
kubectl get nodes
```

#### Install NGINX Ingress Controller:
```bash
kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.7.0/deploy/static/provider/cloud/deploy.yaml
```

#### Install cert-manager:
```bash
kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.12.0/cert-manager.yaml
```

#### Create ClusterIssuer for Let's Encrypt:
```bash
kubectl apply -f - <<EOF
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: letsencrypt-prod
spec:
  acme:
    server: https://acme-v02.api.letsencrypt.org/directory
    email: your-email@example.com
    privateKeySecretRef:
      name: letsencrypt-prod
    solvers:
    - http01:
        ingress:
          class: nginx
EOF
```

### 2. Install Argo CD

Run the installation script:
```bash
chmod +x scripts/install-argo-cd.sh
./scripts/install-argo-cd.sh
```

Or manually:
```bash
kubectl create namespace argocd
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
```

### 3. Access Argo CD

Get the initial admin password:
```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d
```

Port forward to access UI:
```bash
kubectl port-forward svc/argocd-server -n argocd 8080:443
```

Access: https://localhost:8080

### 4. Configure Argo CD with Application

Update the Argo CD Application manifest with your repository:
```bash
# Edit argocd/application.yaml
# Change:
# - repoURL: https://github.com/your-username/ai-task-processor-infra.git
# - email for cert-manager notifications
```

Apply the Application:
```bash
kubectl apply -f argocd/application.yaml
```

### 5. Create the JWT Secret (required before sync)

**No real JWT is stored in Git.** Create the secret in the cluster **before** Argo CD (or `kubectl`) applies workloads that reference `ai-task-processor-secret`:

```bash
kubectl create namespace ai-task-processor --dry-run=client -o yaml | kubectl apply -f -

kubectl create secret generic ai-task-processor-secret \
  --namespace=ai-task-processor \
  --from-literal=JWT_SECRET="$(openssl rand -base64 48)" \
  --dry-run=client -o yaml | kubectl apply -f -
```

See `k8s/secret.example.yaml` for the expected shape (replace `YOUR_JWT_SECRET_HERE` only for local experiments—never commit the filled file).

Optional — Docker registry pull secret:

```bash
kubectl create secret docker-registry regcred \
  --docker-server=docker.io \
  --docker-username=your-username \
  --docker-password=your-password \
  --docker-email=your-email@example.com \
  -n ai-task-processor
```

### 6. Update ConfigMap

Edit `k8s/configmap.yaml` with your domain names (and MongoDB/Redis service names if you change them):

```yaml
FRONTEND_URL: "https://app.yourdomain.com"
REACT_APP_API_URL: "https://api.yourdomain.com/api"
```

Note: the React bundle bakes `REACT_APP_API_URL` at **Docker build** time; the ConfigMap value documents the production API URL and can be used for other tooling—it does not change an already-built frontend image.

### 7. Image registry and tags (Kustomize)

Deployments use abstract image names (`ai-task-processor-*`). **`k8s/kustomization.yaml`** maps them to `docker.io/<username>/...` and `newTag`.

- **Initial setup**: set `docker.io/your-username` in `k8s/kustomization.yaml` `images[].newName` to your Docker Hub user (or adjust for another registry).
- **CI**: the application repo workflow on `main` replaces `docker.io/your-username` with `docker.io/${DOCKER_USERNAME}` and sets all `newTag: latest` entries to the commit **SHA** after each successful build.

You normally do **not** hand-edit deployment image lines.

### 8. Apply Manifests

Either through Argo CD (recommended) or manually with Kustomize:

```bash
kubectl apply -k k8s/
```

## Kubernetes Architecture

### Namespace
- Dedicated namespace: `ai-task-processor`
- Isolation from other applications

### StatefulSets
- **MongoDB**: Single instance with 10Gi persistent storage
- **Redis**: Single instance with 5Gi persistent storage for durability

### Deployments
- **Backend**: 3 replicas with pod anti-affinity
  - Resource requests: 256Mi memory, 200m CPU
  - Resource limits: 512Mi memory, 500m CPU
  - Liveness probe: HTTP /health every 10s
  - Readiness probe: HTTP /health every 5s

- **Frontend**: 2 replicas with pod anti-affinity
  - Resource requests: 128Mi memory, 100m CPU
  - Resource limits: 256Mi memory, 500m CPU
  - Liveness / readiness: HTTP `/` on port 3000

- **Worker**: 3-10 replicas (HPA configured)
  - Auto-scales based on CPU (70%) and memory (80%)
  - Resource requests: 256Mi memory, 200m CPU
  - Resource limits: 512Mi memory, 1000m CPU
  - Liveness / readiness: **exec** probes (`redis-cli`-equivalent Python `PING` against `REDIS_HOST`)

### Services
- **ClusterIP** for internal communication
- **Ingress** for external HTTP(S) access
- Load balancing with NGINX Ingress Controller

### Security
- Non-root users (UID: 1001)
- Read-only root filesystem where possible
- Pod security policies
- Network policies (optional)
- RBAC with service accounts

## Scaling Strategy

### Worker Scaling (HPA)
```
Current Load → Metrics → HPA → Scaling Decision
     ↓
  CPU Usage
  Memory Usage

Scale UP:   When avg CPU > 70% or avg Memory > 80%
Scale DOWN: When avg CPU < 40% (with 5m stabilization)

Min Replicas: 3
Max Replicas: 10
```

### Handling 100k Tasks/Day
```
100,000 tasks/day ÷ 86,400 seconds = ~1.16 tasks/second
Average task processing time: ~2-5 seconds

With 3 workers running continuously:
3 workers × (1 task every 5 seconds) = 0.6 tasks/second

Utilization: 100% → HPA scales to ~6 workers for safety margin

Peak handling: 10 workers × 0.2 tasks/second = 2 tasks/second
```

## Monitoring & Logging

### Check Deployment Status
```bash
# Watch deployments
kubectl get deployments -n ai-task-processor -w

# Check pod status
kubectl get pods -n ai-task-processor

# View logs
kubectl logs -f deployment/backend -n ai-task-processor
kubectl logs -f deployment/worker -n ai-task-processor
kubectl logs -f deployment/frontend -n ai-task-processor

# Describe pods for events
kubectl describe pod <pod-name> -n ai-task-processor
```

### HPA Monitoring
```bash
# Watch HPA status
kubectl get hpa -n ai-task-processor -w

# Detailed HPA information
kubectl describe hpa worker-hpa -n ai-task-processor
```

### Metrics
```bash
# View current metrics
kubectl top nodes
kubectl top pods -n ai-task-processor
```

## Argo CD Operations

### Sync Application
```bash
# Automatic sync is enabled, but you can trigger manual sync
argocd app sync ai-task-processor

# Or via kubectl
kubectl patch application ai-task-processor -n argocd \
  -p '{"status":{"operationState":{"finishedAt":null}}}' \
  --type merge
```

### View Application Status
```bash
argocd app get ai-task-processor

# Or check in UI: https://localhost:8080
```

### Rollback to Previous Version
```bash
argocd app rollback ai-task-processor <revision>
```

## Troubleshooting

### Pod not starting
```bash
kubectl describe pod <pod-name> -n ai-task-processor
kubectl logs <pod-name> -n ai-task-processor
```

### Database connection issues
```bash
# Test MongoDB connection
kubectl exec -it mongo-0 -n ai-task-processor -- mongosh

# Test Redis connection
kubectl exec -it redis-0 -n ai-task-processor -- redis-cli ping
```

### Persistent volume issues
```bash
# Check PVCs
kubectl get pvc -n ai-task-processor

# Check PVs
kubectl get pv
```

### Ingress not working
```bash
# Check ingress
kubectl get ingress -n ai-task-processor
kubectl describe ingress ai-task-processor -n ai-task-processor

# Check certificate
kubectl get certificate -n ai-task-processor
kubectl describe certificate ai-task-processor-cert -n ai-task-processor
```

## Database Backups

### MongoDB Backup
```bash
kubectl exec -it mongo-0 -n ai-task-processor -- \
  mongodump --out /data/backup --db ai-task-processor
```

### Redis Backup
```bash
kubectl exec -it redis-0 -n ai-task-processor -- \
  redis-cli --rdb /data/backup/redis-backup.rdb
```

## Updating Images

On each successful build of **`main`** in the application repository, CI commits updated **`newTag`** (and Docker Hub owner in `newName`) in **`k8s/kustomization.yaml`**. Argo CD auto-sync applies the change.

To pin or roll forward manually, edit **`k8s/kustomization.yaml`** `images:` entries and push; avoid editing raw `image:` lines in Deployments so Kustomize stays the single source of truth.

## Network Policies (Optional)

To restrict traffic between pods:
```bash
kubectl apply -f - <<EOF
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: backend-to-db
  namespace: ai-task-processor
spec:
  podSelector:
    matchLabels:
      app: backend
  policyTypes:
  - Ingress
  ingress:
  - from:
    - podSelector:
        matchLabels:
          app: frontend
EOF
```

## Disaster Recovery

### Backup etcd
```bash
# On control node
sudo etcdctl snapshot save backup.db
```

### Restore from backup
```bash
# Restore database via Kubernetes Job
# See scripts/restore-backup.sh
```

## Production Checklist

- [ ] Update all image registries to use private registry
- [ ] Generate strong JWT secret
- [ ] Configure Let's Encrypt email for certificate renewal
- [ ] Set resource requests/limits appropriately for your workload
- [ ] Configure monitoring (Prometheus, Grafana, ELK)
- [ ] Set up backup strategy for databases
- [ ] Configure logging with Loki, Fluentd, or similar
- [ ] Enable RBAC policies
- [ ] Configure network policies
- [ ] Set up alerts and notifications
- [ ] Test disaster recovery procedures
- [ ] Document runbooks for operational procedures

## Contributing

Changes to infrastructure should be tested in a staging environment before deploying to production.

## Support

For issues and questions, please open an issue on GitHub.
