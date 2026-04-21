#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="microservices"

if ! command -v kubectl >/dev/null 2>&1; then
  echo "kubectl not found. Please install kubectl first."
  exit 1
fi

echo "Deleting namespace: $NAMESPACE"
kubectl delete namespace "$NAMESPACE" --ignore-not-found=true

echo "Cleanup complete."
