#!/bin/bash
# scripts/install-argo-cd.sh
set -e

echo "Installing Argo CD..."

# Create argocd namespace
kubectl create namespace argocd || true

# Install Argo CD
kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

echo "Waiting for Argo CD to be ready..."
kubectl wait --for=condition=available --timeout=300s deployment/argocd-server -n argocd

# Get initial password
echo ""
echo "=========================================="
echo "Argo CD Installed Successfully!"
echo "=========================================="
echo ""
echo "Initial Admin Password:"
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d
echo ""
echo ""
echo "To access Argo CD UI:"
echo "1. Port forward: kubectl port-forward svc/argocd-server -n argocd 8080:443"
echo "2. Open: https://localhost:8080"
echo "3. Username: admin"
echo ""
echo "To change the password (after first login):"
echo "argocd account update-password"
echo ""
