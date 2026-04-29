# Deployment Runbook

## Pre-Deployment Checklist

- [ ] All tests pass locally
- [ ] Code review completed
- [ ] Security scan passed
- [ ] Database migration tested
- [ ] Backup created
- [ ] Communication sent to stakeholders
- [ ] Rollback plan documented

## Deployment Procedures

### Local Development Deployment

```bash
# Fresh start
make clean
make install
make build
make up

# Verify services
make healthcheck

# Run tests
make test
make lint
```

### Staging Deployment

```bash
# Update staging configuration
kubectl set image deployment/backend \
  backend=docker.io/your-username/ai-task-processor-backend:COMMIT_SHA \
  -n ai-task-processor-staging

# Monitor rollout
kubectl rollout status deployment/backend -n ai-task-processor-staging -w

# Run smoke tests
./scripts/smoke-tests.sh staging
```

### Production Deployment

```bash
# Automated via Argo CD when pushing to main branch
# Monitor in Argo CD UI or:

argocd app get ai-task-processor
argocd app sync ai-task-processor
kubectl rollout status deployment/backend -n ai-task-processor -w
```

## Emergency Rollback

### Manual Rollback

```bash
# Get previous deployment
kubectl rollout history deployment/backend -n ai-task-processor

# Rollback to previous version
kubectl rollout undo deployment/backend -n ai-task-processor

# Or rollback to specific revision
kubectl rollout undo deployment/backend --to-revision=2 -n ai-task-processor

# Verify rollback
kubectl rollout status deployment/backend -n ai-task-processor
```

### Argo CD Rollback

```bash
# Get previous revision
argocd app history ai-task-processor

# Rollback to previous sync
argocd app rollback ai-task-processor

# Or rollback to specific revision
argocd app rollback ai-task-processor 2
```

## Post-Deployment Validation

```bash
# Check pod health
kubectl get pods -n ai-task-processor
kubectl describe pods -n ai-task-processor

# Check service endpoints
kubectl get svc -n ai-task-processor
kubectl get ingress -n ai-task-processor

# Monitor resource usage
kubectl top pods -n ai-task-processor
kubectl top nodes

# Check logs
kubectl logs -f deployment/backend -n ai-task-processor
kubectl logs -f deployment/worker -n ai-task-processor

# Test application
curl https://api.your-domain.com/health
curl https://app.your-domain.com
```

## Incident Response

### Service Down

1. **Assess Impact**
   ```bash
   kubectl get pods -n ai-task-processor
   kubectl describe nodes
   ```

2. **Check Logs**
   ```bash
   kubectl logs -f deployment/backend -n ai-task-processor
   kubectl logs -f deployment/worker -n ai-task-processor
   ```

3. **Check Database**
   ```bash
   kubectl exec -it mongo-0 -n ai-task-processor -- mongosh
   > db.adminCommand("ping")
   ```

4. **Restart Service**
   ```bash
   kubectl rollout restart deployment/backend -n ai-task-processor
   kubectl rollout restart deployment/worker -n ai-task-processor
   ```

### Memory Issues

```bash
# Check current usage
kubectl top pods -n ai-task-processor

# Increase limits
kubectl set resources deployment/backend \
  --limits=memory=1Gi \
  -n ai-task-processor

# Scale down
kubectl scale deployment/worker --replicas=2 -n ai-task-processor
```

### High CPU Usage

```bash
# Monitor
kubectl get hpa -n ai-task-processor -w

# Check worker load
kubectl logs -f deployment/worker -n ai-task-processor | grep "Processing"

# Manual scale if needed
kubectl scale deployment/worker --replicas=8 -n ai-task-processor
```

## Database Maintenance

### Backup Before Deployment

```bash
# MongoDB backup
kubectl exec -it mongo-0 -n ai-task-processor -- \
  mongodump --out /tmp/backup --db ai-task-processor

# Redis backup
kubectl exec -it redis-0 -n ai-task-processor -- \
  redis-cli --rdb /tmp/dump.rdb
```

### Database Migration

```bash
# Create migration job
kubectl create job migrate-db-$(date +%s) \
  --image=mongo:6.0 \
  -- mongosh mongodb://mongo:27017/ai-task-processor \
  --eval "db.tasks.createIndex({userId: 1, createdAt: -1})"
```

## Monitoring During Deployment

```bash
# Real-time pod updates
watch -n 2 'kubectl get pods -n ai-task-processor'

# CPU/Memory monitoring
watch -n 2 'kubectl top pods -n ai-task-processor'

# Event monitoring
kubectl get events -n ai-task-processor -w

# Tail logs
kubectl logs -f deployment/backend -n ai-task-processor & \
kubectl logs -f deployment/worker -n ai-task-processor &
```

## Communication

### Pre-Deployment

```
Subject: Scheduled Maintenance - AI Task Processor Platform
Time: [DATE] [TIME] UTC
Duration: ~30 minutes
Impact: [Frontend/API/Services] may be temporarily unavailable

We're deploying updates to improve performance and stability.
```

### During Deployment

- Monitor Slack/Teams channel
- Provide status updates every 10 minutes
- Escalate issues immediately

### Post-Deployment

```
Subject: Deployment Complete - AI Task Processor Platform
Status: ✓ Successful
Features: [List new features/fixes]
Performance: [Any improvements]
Next Steps: Monitor for next 24 hours
```

## Deployment Log Template

```
Deployment Date: _______________
Deployer: _______________
Version: _______________
Services Deployed: _______________

Pre-Deployment Status:
- [ ] All tests passed
- [ ] Security scan passed
- [ ] Backups created
- [ ] Communication sent

Deployment Process:
Start Time: _______________
End Time: _______________
Status: [ ] Success [ ] Partial [ ] Failure

Issues Encountered:
_________________________________

Resolution:
_________________________________

Post-Deployment Validation:
- [ ] All pods running
- [ ] Services responsive
- [ ] Logs clean
- [ ] Metrics healthy

Sign-Off:
Deployed By: _______________
Approved By: _______________
Date: _______________
```

## Quick Reference

| Issue | Command |
|-------|---------|
| Restart Backend | `kubectl rollout restart deployment/backend -n ai-task-processor` |
| Scale Workers | `kubectl scale deployment/worker --replicas=5 -n ai-task-processor` |
| View Logs | `kubectl logs -f deployment/backend -n ai-task-processor` |
| Rollback | `kubectl rollout undo deployment/backend -n ai-task-processor` |
| Check Status | `kubectl get pods -n ai-task-processor` |
| Monitor Resources | `kubectl top pods -n ai-task-processor` |

## Escalation Path

1. **Level 1**: On-call engineer
   - Check logs
   - Restart services
   - Monitor metrics

2. **Level 2**: Team lead
   - Database issues
   - Rollback decision
   - External communication

3. **Level 3**: Platform engineer
   - Infrastructure issues
   - Cluster recovery
   - Major incidents

## References

- [Kubernetes Troubleshooting](https://kubernetes.io/docs/tasks/debug-application-cluster/)
- [Argo CD Documentation](https://argoproj.github.io/argo-cd/)
- [MongoDB Backup Strategies](https://docs.mongodb.com/manual/core/backups/)
- [Incident Response Best Practices](https://incident.io/)
