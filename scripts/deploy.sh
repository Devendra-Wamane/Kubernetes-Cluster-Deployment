#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

cd "$ROOT_DIR"

if command -v kubectl >/dev/null 2>&1; then
  echo "Applying Kubernetes manifests from k8s/..."
  kubectl apply -k k8s
  echo "Deploy complete."
else
  echo "kubectl not found. Please install kubectl first."
  exit 1
fi
