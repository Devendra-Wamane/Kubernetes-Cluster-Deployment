#!/bin/bash

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
NAMESPACE="microservices"
MINIKUBE_PROFILE="${MINIKUBE_PROFILE:-minikube}"
TIMEOUT=300
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../k8s" && pwd)"

# Logging functions
log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

# Check prerequisites
check_prerequisites() {
    log_info "Checking prerequisites..."

    if ! command -v kubectl &> /dev/null; then
        log_error "kubectl is not installed"
        exit 1
    fi

    if ! command -v minikube &> /dev/null; then
        log_error "minikube is not installed"
        exit 1
    fi

    log_success "All prerequisites met"
}

# Start Minikube cluster
start_minikube() {
    log_info "Starting Minikube cluster..."

    if minikube status -p "$MINIKUBE_PROFILE" 2>&1 | grep -q "Running"; then
        log_warning "Minikube is already running"
    else
        minikube start \
            --profile "$MINIKUBE_PROFILE" \
            --driver docker \
            --cpus 4 \
            --memory 8192 \
            --addons metrics-server
        log_success "Minikube cluster started"
    fi

    # Configure docker to use minikube
    eval "$(minikube docker-env -p "$MINIKUBE_PROFILE")"
}

# Build Docker images
build_images() {
    log_info "Building Docker images..."

    local images=(
        "user-service:./user-service"
        "product-service:./product-service"
        "api-gateway:./api-gateway"
    )

    cd "$(dirname "$SCRIPT_DIR")/.."

    for image in "${images[@]}"; do
        IFS=':' read -r name path <<< "$image"
        log_info "Building microservices-cicd-project-$name..."
        docker build -t "microservices-cicd-project-$name:latest" "$path"
    done

    log_success "All Docker images built successfully"
}

# Deploy manifests in order
deploy_manifests() {
    log_info "Deploying Kubernetes manifests..."

    # Create namespace
    kubectl apply -f "$SCRIPT_DIR/namespace.yaml"
    log_success "Namespace created"

    # Create secrets and configs
    kubectl apply -f "$SCRIPT_DIR/secrets.yaml"
    kubectl apply -f "$SCRIPT_DIR/configmap.yaml"
    kubectl apply -f "$SCRIPT_DIR/postgres-init-configmap.yaml"
    log_success "Secrets and ConfigMaps created"

    # Deploy database
    kubectl apply -f "$SCRIPT_DIR/postgres-pvc.yaml"
    kubectl apply -f "$SCRIPT_DIR/postgres-deployment.yaml"
    kubectl apply -f "$SCRIPT_DIR/postgres-service.yaml"
    log_success "PostgreSQL deployed"

    # Wait for database to be ready
    log_info "Waiting for PostgreSQL to be ready (timeout: ${TIMEOUT}s)..."
    if kubectl wait --for=condition=ready pod \
        -l app=postgres \
        -n "$NAMESPACE" \
        --timeout="${TIMEOUT}s" 2>/dev/null; then
        log_success "PostgreSQL is ready"
    else
        log_error "PostgreSQL failed to become ready within timeout"
        exit 1
    fi

    # Deploy application services
    kubectl apply -f "$SCRIPT_DIR/user-service-deployment.yaml"
    kubectl apply -f "$SCRIPT_DIR/user-service-service.yaml"
    log_success "User Service deployed"

    kubectl apply -f "$SCRIPT_DIR/product-service-deployment.yaml"
    kubectl apply -f "$SCRIPT_DIR/product-service-service.yaml"
    log_success "Product Service deployed"

    kubectl apply -f "$SCRIPT_DIR/api-gateway-deployment.yaml"
    kubectl apply -f "$SCRIPT_DIR/api-gateway-service.yaml"
    log_success "API Gateway deployed"

    # Deploy autoscaling and PDBs
    kubectl apply -f "$SCRIPT_DIR/user-service-hpa.yaml"
    kubectl apply -f "$SCRIPT_DIR/product-service-hpa.yaml"
    kubectl apply -f "$SCRIPT_DIR/api-gateway-hpa.yaml"
    log_success "HPA configurations applied"

    kubectl apply -f "$SCRIPT_DIR/pod-disruption-budgets.yaml"
    log_success "Pod Disruption Budgets applied"

    # Deploy observability stack
    if [ -d "$SCRIPT_DIR/observability" ]; then
        log_info "Deploying observability stack..."
        kubectl apply -k "$SCRIPT_DIR/observability"
        log_success "Observability stack deployed"
    fi
}

# Verify deployment
verify_deployment() {
    log_info "Verifying deployment..."

    local expected_pods=7  # 1 postgres + 2 user-service + 2 product-service + 2 api-gateway
    local timeout=300
    local start_time=$(date +%s)

    while true; do
        local ready_pods=$(kubectl get pods -n "$NAMESPACE" \
            -o jsonpath='{.items[].status.conditions[?(@.type=="Ready")].status}' | \
            grep -o "True" | wc -l)

        if [ "$ready_pods" -ge "$expected_pods" ]; then
            log_success "All pods are ready ($ready_pods/$expected_pods)"
            break
        fi

        local elapsed=$(($(date +%s) - start_time))
        if [ "$elapsed" -gt "$timeout" ]; then
            log_error "Pods did not become ready within timeout ($elapsed s / $timeout s)"
            log_info "Current pod status:"
            kubectl get pods -n "$NAMESPACE"
            exit 1
        fi

        log_info "Waiting for pods to be ready ($ready_pods/$expected_pods)... (${elapsed}s/${timeout}s)"
        sleep 5
    done

    # Display all resources
    log_info "Current deployments:"
    kubectl get deployments -n "$NAMESPACE"

    log_info "Current pods:"
    kubectl get pods -n "$NAMESPACE"

    log_info "Current services:"
    kubectl get svc -n "$NAMESPACE"

    log_info "Current HPAs:"
    kubectl get hpa -n "$NAMESPACE"

    log_success "Deployment verification complete"
}

# Show deployment summary
show_summary() {
    log_info "Deployment Summary:"
    echo "===================="
    echo "Namespace: $NAMESPACE"
    echo ""
    echo "Expected Endpoints:"
    echo "  - API Gateway (port 3000): http://localhost:3000"
    echo "  - User Service (port 3001): http://localhost:3001"
    echo "  - Product Service (port 3002): http://localhost:3002"
    echo ""
    echo "Access Services:"
    echo "  kubectl port-forward -n $NAMESPACE svc/api-gateway 8080:3000"
    echo "  kubectl port-forward -n $NAMESPACE svc/user-service 8001:3001"
    echo "  kubectl port-forward -n $NAMESPACE svc/product-service 8002:3002"
    echo ""
    echo "Useful Commands:"
    echo "  View logs: kubectl logs -n $NAMESPACE -l app=<service-name> -f"
    echo "  Check HPA status: kubectl get hpa -n $NAMESPACE -w"
    echo "  Describe deployment: kubectl describe deployment -n $NAMESPACE <deployment-name>"
    echo "  Get pod details: kubectl get pods -n $NAMESPACE -o wide"
    echo ""
    echo "Rolling Update:"
    echo "  kubectl set image deployment/api-gateway -n $NAMESPACE api-gateway=microservices-cicd-project-api-gateway:v2"
    echo ""
    echo "Cleanup:"
    echo "  kubectl delete namespace $NAMESPACE"
    echo "===================="
}

# Test endpoints
test_endpoints() {
    log_info "Testing endpoints..."

    local api_gateway_pod=$(kubectl get pods -n "$NAMESPACE" -l app=api-gateway -o jsonpath='{.items[0].metadata.name}')

    if [ -z "$api_gateway_pod" ]; then
        log_warning "No API Gateway pod found"
        return
    fi

    log_info "Testing health endpoint..."
    kubectl exec -n "$NAMESPACE" "$api_gateway_pod" -- curl -s http://localhost:3000/health || true

    log_success "Basic endpoint test completed"
}

# Cleanup function
cleanup() {
    log_warning "Cleaning up deployment..."
    kubectl delete namespace "$NAMESPACE" --ignore-not-found=true
    log_success "Cleanup complete"
}

# Main function
main() {
    local command="${1:-deploy}"

    case "$command" in
        deploy)
            log_info "Starting full deployment of microservices cluster..."
            check_prerequisites
            start_minikube
            build_images
            deploy_manifests
            verify_deployment
            test_endpoints
            show_summary
            log_success "Microservices cluster deployment complete!"
            ;;
        verify)
            log_info "Verifying deployment..."
            verify_deployment
            ;;
        test)
            log_info "Testing endpoints..."
            test_endpoints
            ;;
        cleanup)
            cleanup
            ;;
        logs)
            local service="${2:-api-gateway}"
            kubectl logs -n "$NAMESPACE" -l app="$service" -f
            ;;
        shell)
            local service="${2:-api-gateway}"
            local pod=$(kubectl get pods -n "$NAMESPACE" -l app="$service" -o jsonpath='{.items[0].metadata.name}')
            kubectl exec -it -n "$NAMESPACE" "$pod" -- /bin/bash
            ;;
        *)
            echo "Usage: $0 {deploy|verify|test|cleanup|logs <service>|shell <service>}"
            echo ""
            echo "Commands:"
            echo "  deploy    - Full deployment of microservices cluster"
            echo "  verify    - Verify deployment status"
            echo "  test      - Test endpoints"
            echo "  cleanup   - Delete all resources"
            echo "  logs      - Stream logs from a service"
            echo "  shell     - Open shell into a pod"
            exit 1
            ;;
    esac
}

# Run main function
main "$@"
