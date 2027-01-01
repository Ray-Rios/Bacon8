#!/bin/bash
set -e
cd "$(dirname "${BASH_SOURCE[0]}")/.."  # run from the repository root, whatever the caller's directory

# Usage help
if [[ "$*" == *"--help"* ]] || [[ "$*" == *"-h"* ]]; then
    cat << EOF
🚀 Bacon8 Production Deployment Script

Usage: $0 [OPTIONS]

OPTIONS:
    --fresh         Fresh install mode: Delete database PVC and restore from backup
                    (Default: Preserve existing database between deployments)
    --no-build      Deploy the bacon8:prod image that is already there instead of
                    building one. For a deploy that stopped after the site was taken
                    down, and for going back: docker tag bacon8:previous bacon8:prod
    # NOTE: This script intentionally does NOT create a Kubernetes cluster.
    # It expects a kubeconfig/cluster to be available.
    --help, -h      Show this help message

EXAMPLES:
    $0              # Normal deployment - preserves database
    $0 --fresh      # Fresh install - wipes database and restores from backup
    $0 --no-build   # Bring up the image that is there, without a build

BEHAVIOR:
    Every mode:
        - Builds the new image first, while the site stays up. If anything goes
          wrong up to there, the site was never touched
        - Then backs up, takes the site down and brings the new version up
    
    Normal Mode (default):
        - Backs up database before deployment
        - Preserves postgres PVC across namespace deletion
        - Existing database data is kept intact
        - Only imports backup if database is empty
    
    Fresh Install Mode (--fresh):
        - Backs up database before deployment
        - Deletes database PVC (wipes all data)
        - Restores from most recent backup after deployment
        - Use this for clean slate deployments

EOF
    exit 0
fi

# CLI flags
# The script uses a standard docker build; avoid build flags to preserve default behavior
FRESH_INSTALL=false
NO_BUILD=false
for arg in "$@"; do
    case "$arg" in
        --fresh) FRESH_INSTALL=true ;;
        --no-build) NO_BUILD=true ;;
        *) echo "❌ Unknown option: $arg (see $0 --help)"; exit 1 ;;
    esac
done
if [ "$FRESH_INSTALL" = true ]; then
    echo "🆕 FRESH INSTALL MODE: Database will be completely wiped and restored from backup"
fi

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Function to print colored output
print_status() {
    echo -e "${GREEN}✅ $1${NC}"
}

print_warning() {
    echo -e "${YELLOW}⚠️  $1${NC}"
}

print_error() {
    echo -e "${RED}❌ $1${NC}"
}

# However the script ends, its last lines say what became of the site
SITE=untouched   # untouched -> down -> up
DOWN_SINCE=0
minutes() { echo "$(($1 / 60)) min $(($1 % 60)) s"; }
on_exit() {
    local code=$?
    trap - EXIT
    if [ "$code" -ne 0 ]; then
        echo ""
        case "$SITE" in
            untouched)
                print_error "The deploy stopped before the site was touched: it is as it was when the deploy began. The reason is above." ;;
            down)
                print_error "The deploy stopped after the old version was taken down: THE SITE IS DOWN. The reason is above."
                echo "   To try again with the image that was built:  bash scripts/deploy-prod.sh --no-build"
                echo "   To go back to the version from before:       docker tag bacon8:previous bacon8:prod && bash scripts/deploy-prod.sh --no-build" ;;
            up)
                print_warning "The new version came up, but a step after that failed. The reason is above." ;;
        esac
    fi
    exit "$code"
}
trap on_exit EXIT

# Database configuration
DB_USER=${DB_USER:-postgres}
DB_NAME=${DB_NAME:-bacon8_prod}
GAMES_DB_NAME=${GAMES_DB_NAME:-bacon8_games_prod}
PGPASSWORD=${PGPASSWORD:-postgres}  # Set appropriately

# Backup directory
BACKUP_DIR=${BACKUP_DIR:-./backups}
mkdir -p "$BACKUP_DIR"
echo "📁 Using backup directory: $BACKUP_DIR"

# ----------------------------------------------------------------------------
# PART 1: WHILE THE OLD VERSION KEEPS SERVING
#
# All that is slow or can fail happens here: the checks, the build and what comes
# from the internet. Until 2026-12-30 the namespace was deleted first, so the site
# was down for the whole build, and a build that failed left it down.
# ----------------------------------------------------------------------------
echo "🥓 Deploying Production"
echo "======================================"

# Pre-flight checks
echo "🔍 Running pre-flight checks..."

# Check if kubectl is available
if ! command -v kubectl &> /dev/null; then
    print_error "kubectl is not installed or not in PATH"
    exit 1
fi
print_status "kubectl is available"

# Note: Linting is handled by GitHub Actions CI
# Docker build will catch any real compilation errors
print_status "Skipping pre-deployment linting (handled by CI)"

# Check if Docker is available
if ! command -v docker &> /dev/null; then
    print_error "Docker is not installed or not in PATH"
    exit 1
fi
print_status "Docker is available"

# Check if we can connect to Kubernetes cluster
if ! kubectl cluster-info &> /dev/null; then
    print_error "Cannot connect to Kubernetes cluster"
    exit 1
fi
print_status "Kubernetes cluster is accessible"

# Manifests that don't render would stop the deploy half way, with the site down.
# (The output holds secrets: it goes nowhere.)
kubectl kustomize k3s/overlays/prod/ > /dev/null
for plugin_k3s in plugins/*/k3s; do
    [ -f "$plugin_k3s/kustomization.yaml" ] || continue
    kubectl kustomize "$plugin_k3s" > /dev/null
done
for settings in plugins/*/k3s/hub-env.yaml; do
    [ ! -f "$settings" ] || kubectl create --dry-run=client -f "$settings" > /dev/null
done
print_status "Kubernetes manifests render"

if [ "$NO_BUILD" = true ]; then
    if ! docker image inspect bacon8:prod > /dev/null 2>&1; then
        print_error "--no-build needs a bacon8:prod image, and there is none"
        exit 1
    fi
    print_warning "Not building: deploying the bacon8:prod image from $(docker image inspect -f '{{.Created}}' bacon8:prod)"
else
    echo "🔨 Building production Docker image with BuildKit (the site stays up meanwhile)..."

    # what the last builds left behind, so this one reuses its space (each deploy used to make Docker's disk file on C: grow)
    bash scripts/docker-tidy.sh || true

    # Built as bacon8:next. A pod that restarts during the build takes bacon8:prod, which has to be the old version until the
    # site is taken down.
    # Use multi-stage Dockerfile for faster builds
    docker build --no-cache -f Dockerfile.multistage -t "bacon8:next" --progress=plain --build-arg "MIX_ENV=prod" .
    print_status "Production image built: bacon8:next"
fi

# NOTE: game server images are NOT built here. A game plugin that runs its
# own servers ships its own build pipeline (for example
# plugins/<slug>/deploy-game.sh), and the two usually meet at an image name in
# plugins/<slug>/k3s/hub-env.yaml, which this script applies along with
# everything else.

# Deploy SSL infrastructure first
echo "🔒 Deploying SSL infrastructure..."

# (Both of these are pinned versions. When they can't be fetched, what is installed already does; the waits below stop the
# deploy when there is nothing installed.)
FETCH_FAILED="It couldn't be fetched or applied: going on with what is installed"

# Install cert-manager with CRDs
echo "📦 Installing cert-manager..."
kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.13.2/cert-manager.yaml || print_warning "$FETCH_FAILED"
print_status "Cert-manager applied"

# Wait for cert-manager to be ready
echo "⏳ Waiting for cert-manager to be ready..."
kubectl wait --for=condition=available --timeout=300s deployment/cert-manager -n cert-manager
kubectl wait --for=condition=available --timeout=300s deployment/cert-manager-webhook -n cert-manager
kubectl wait --for=condition=available --timeout=300s deployment/cert-manager-cainjector -n cert-manager
print_status "Cert-manager is ready"

# Install nginx ingress controller
echo "📦 Installing nginx ingress controller..."
kubectl create namespace ingress-nginx --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.8.2/deploy/static/provider/cloud/deploy.yaml || print_warning "$FETCH_FAILED"
print_status "Nginx ingress controller applied"

# Wait for nginx ingress to be ready
echo "⏳ Waiting for nginx ingress to be ready..."
kubectl wait --namespace ingress-nginx \
  --for=condition=ready pod \
  --selector=app.kubernetes.io/component=controller \
  --timeout=300s
print_status "Nginx ingress controller is ready"

# Now deploy cluster issuers (path fix)
if [ -f "k3s/ssl/cluster-issuer.yaml" ]; then
    echo "🔐 Applying Let's Encrypt cluster issuers..."
    kubectl apply -f k3s/ssl/cluster-issuer.yaml
    print_status "Let's Encrypt cluster issuers applied"
else
    print_warning "Cluster issuer manifest k3s/ssl/cluster-issuer.yaml not found; skipping (ensure issuers exist)"
fi

# ----------------------------------------------------------------------------
# PART 2: THE SWITCH
# ----------------------------------------------------------------------------

# Asked once, and an answer that can't be had stops the deploy: "no connection" must never read as "no namespace, so nothing to
# back up or to preserve".
NAMESPACE_EXISTS=$(kubectl get namespace bacon8 --ignore-not-found -o name)

if [ -n "$NAMESPACE_EXISTS" ]; then
    echo "🍑 Backin'dat sql up (if exists)"
    TIMESTAMP=$(date +%Y%m%d_%H%M%S)
    
    if ! kubectl get deployment -n bacon8 postgres &>/dev/null; then
        print_warning "Postgres deployment not found, skipping database backup."
    else
        POD_NAME=$(kubectl get pods -n bacon8 -l app=postgres -o jsonpath="{.items[0].metadata.name}")
        # Both databases, each written to a .part file first: a dump that fails
        # half way must never become the "newest backup" a fresh install restores.
        # A failed backup stops the deploy here, before the namespace is deleted.
        backup_db() { # $1 database, $2 file prefix
            local out="$BACKUP_DIR/${2}_$TIMESTAMP.sql"
            if kubectl exec -n bacon8 "$POD_NAME" -- env PGPASSWORD="$PGPASSWORD" pg_dump -U "$DB_USER" -h db -d "$1" > "$out.part" && [ -s "$out.part" ]; then
                mv "$out.part" "$out"
                # Keep only the 10 most recent of each
                ls -t "$BACKUP_DIR"/"$2"_*.sql 2>/dev/null | tail -n +11 | xargs rm -f
                print_status "$1 backed up to $(basename "$out")"
            else
                rm -f "$out.part"
                print_error "Backup of $1 failed - stopping before anything is deleted"
                exit 1
            fi
        }
        backup_db "$DB_NAME" db_backup
        backup_db "$GAMES_DB_NAME" games_backup
    fi

    echo "🔴 Backing up Redis data..."
    if ! kubectl get deployment -n bacon8 redis &>/dev/null; then
        print_warning "Redis deployment not found, skipping Redis backup."
    else
        REDIS_POD=$(kubectl get pods -n bacon8 -l app=redis -o jsonpath="{.items[0].metadata.name}")
        if [ -n "$REDIS_POD" ]; then
            # Check if Redis is running
            if kubectl exec -n bacon8 "$REDIS_POD" -- redis-cli ping 2>/dev/null | grep -q PONG; then
                # Create Redis backup using BGSAVE and copy the dump
                kubectl exec -n bacon8 "$REDIS_POD" -- redis-cli BGSAVE
                # Wait for background save to complete
                echo "Waiting for Redis background save to complete..."
                sleep 10
                # Copy the dump file from the container to local backup directory
                if kubectl cp "bacon8/$REDIS_POD:/data/dump.rdb" "$BACKUP_DIR/redis_backup_$TIMESTAMP.rdb" 2>/dev/null; then
                    # Keep only 10 most recent Redis backups
                    ls -t "$BACKUP_DIR"/redis_backup_*.rdb 2>/dev/null | tail -n +11 | xargs rm -f 2>/dev/null || true
                    print_status "Redis data backed up to redis_backup_$TIMESTAMP.rdb"
                else
                    print_warning "Failed to copy Redis dump file - Redis may be empty"
                fi
            else
                print_warning "Redis is not responding, skipping backup"
            fi
        else
            print_warning "No Redis pod found to backup"
        fi
    fi

    echo "🔐 Backing up Let's Encrypt certificates (multi-doc YAML)..."
    CERT_BACKUP_FILE="$BACKUP_DIR/letsencrypt_backup_${TIMESTAMP}.yaml"
    : > "$CERT_BACKUP_FILE"
    # Primary labeled secrets (each becomes its own document)
    for S in $(kubectl get secret -n bacon8 -l cert-manager.io/certificate-name -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null || true); do
        kubectl get secret "$S" -n bacon8 -o yaml 2>/dev/null >> "$CERT_BACKUP_FILE" || true
        echo "---" >> "$CERT_BACKUP_FILE"
    done
    # Additional TLS secrets with cert-manager annotations
    TLS_SECRET_NAMES=$(kubectl get secret -n bacon8 -o jsonpath='{range .items[?(@.type=="kubernetes.io/tls")]}{.metadata.name}{"\n"}{end}' 2>/dev/null || true)
    for S in $TLS_SECRET_NAMES; do
        HAS_CM=$(kubectl get secret "$S" -n bacon8 -o jsonpath='{.metadata.annotations.cert-manager\.io/certificate-name}' 2>/dev/null || true)
        if [ -n "$HAS_CM" ]; then
            # Avoid duplicate (skip if already included above)
            if ! grep -q "name: $S" "$CERT_BACKUP_FILE"; then
                kubectl get secret "$S" -n bacon8 -o yaml 2>/dev/null >> "$CERT_BACKUP_FILE" || true
                echo "---" >> "$CERT_BACKUP_FILE"
            fi
        fi
    done
    # Certificate CRs (each as its own document)
    for C in $(kubectl get certificates.cert-manager.io -n bacon8 -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null || true); do
        kubectl get certificate "$C" -n bacon8 -o yaml 2>/dev/null >> "$CERT_BACKUP_FILE" || true
        echo "---" >> "$CERT_BACKUP_FILE"
    done
    # Trim trailing separator if file ends with ---
    sed -i '$ {/^---$/d;}' "$CERT_BACKUP_FILE" 2>/dev/null || true
    # Symlink / copy latest for convenience
    if [ -s "$CERT_BACKUP_FILE" ]; then
        cp "$CERT_BACKUP_FILE" "$BACKUP_DIR/letsencrypt_backup.yaml"
        print_status "Certificates backed up to $CERT_BACKUP_FILE (latest copy: letsencrypt_backup.yaml)"
        # Keep only 10 most recent cert backups
        ls -t "$BACKUP_DIR"/letsencrypt_backup_*.yaml 2>/dev/null | tail -n +11 | xargs rm -f 2>/dev/null || true
    else
        print_warning "No certificate data found to backup (possibly first issuance pending)"
        rm -f "$CERT_BACKUP_FILE" 2>/dev/null || true
    fi
fi

echo "🧹 Cleaning up old deployment..."

# Check if namespace exists and preserve PVCs if it does (unless --fresh flag is used)
if [ -n "$NAMESPACE_EXISTS" ]; then
    if [ "$FRESH_INSTALL" = false ]; then
        echo "💾 Preserving PVCs before namespace deletion..."
        
        # Preserve postgres PVC (dynamic storage)
        if kubectl get pvc postgres-pvc -n bacon8 &> /dev/null; then
            kubectl get pvc postgres-pvc -n bacon8 -o yaml > "$BACKUP_DIR/postgres-pvc-backup.yaml"
            
            # Get the PV name
            PV_NAME=$(kubectl get pvc postgres-pvc -n bacon8 -o jsonpath='{.spec.volumeName}')
            
            if [ -n "$PV_NAME" ]; then
                # Change the PV reclaim policy to Retain so it won't be deleted
                kubectl patch pv "$PV_NAME" -p '{"spec":{"persistentVolumeReclaimPolicy":"Retain"}}'
                print_status "Database PV $PV_NAME set to Retain policy"
            fi
        fi
        
        # Preserve bacon8-uploads PV (manual storage - just needs reclaim policy)
        if kubectl get pv bacon8-uploads-local-pv &> /dev/null; then
            kubectl patch pv bacon8-uploads-local-pv -p '{"spec":{"persistentVolumeReclaimPolicy":"Retain"}}'
            print_status "Bacon8 uploads PV set to Retain policy"
        fi
        if kubectl get pv bacon8-releases-local-pv &> /dev/null; then
            kubectl patch pv bacon8-releases-local-pv -p '{"spec":{"persistentVolumeReclaimPolicy":"Retain"}}'
        fi
    else
        echo "🗑️  Fresh install: PVCs will NOT be preserved"
        # Remove backup file if it exists
        rm -f "$BACKUP_DIR/postgres-pvc-backup.yaml"
    fi
fi

# The new image becomes bacon8:prod, the one before stays as bacon8:previous (to go back: docs/UPDATING.md §6). Only a version
# that runs is worth keeping as that: after a deploy that never came up, bacon8:previous stays the last one that did.
if [ "$NO_BUILD" = false ]; then
    RUNNING_PODS=$(kubectl get deployment bacon8-web -n bacon8 --ignore-not-found -o jsonpath='{.status.availableReplicas}')
    if [ "${RUNNING_PODS:-0}" -gt 0 ] || ! docker image inspect bacon8:previous > /dev/null 2>&1; then
        docker tag bacon8:prod bacon8:previous 2>/dev/null || true
    else
        print_warning "The site wasn't running, so bacon8:previous stays the version it was"
    fi
    docker tag bacon8:next bacon8:prod
    docker rmi bacon8:next > /dev/null || true   # only the name goes, the image stays as bacon8:prod
    print_status "The new image is bacon8:prod now"
fi

# From here on the site is down
SITE=down
DOWN_SINCE=$SECONDS
echo "⏬ Taking the site down ($(date +%H:%M:%S))"

# The Cloudflare Tunnel's token (k3s/cloudflared/README.md) is made by hand and is in no file: it is carried over the namespace's
# end in this variable. Without a tunnel there is none, and nothing happens.
TUNNEL_TOKEN=$(kubectl get secret cloudflared-token -n bacon8 -o jsonpath='{.data.token}' 2>/dev/null || true)

# Try to delete namespace, but continue even if it fails (e.g. EOF, doesn't exist, etc.)
kubectl delete namespace bacon8 --ignore-not-found=true || echo "Namespace bacon8 doesn't exist or couldn't be deleted - continuing anyway"

# Wait for namespace to be fully deleted
echo "⏳ Waiting for namespace to be fully deleted..."
while kubectl get namespace bacon8 &> /dev/null; do
    echo -n "."
    sleep 2
done
echo ""
print_status "Namespace deleted"

# Reclaim retained PVs
echo "♻️  Reclaiming retained PVs..."

# Reclaim postgres PV (dynamic storage)
if [ -f "$BACKUP_DIR/postgres-pvc-backup.yaml" ]; then
    PV_NAME=$(grep "volumeName:" "$BACKUP_DIR/postgres-pvc-backup.yaml" | awk '{print $2}')
    
    if [ -n "$PV_NAME" ] && kubectl get pv "$PV_NAME" &> /dev/null; then
        PV_STATUS=$(kubectl get pv "$PV_NAME" -o jsonpath='{.status.phase}')
        
        if [ "$PV_STATUS" = "Released" ]; then
            # Remove claimRef to make it Available again
            kubectl patch pv "$PV_NAME" --type json -p='[{"op": "remove", "path": "/spec/claimRef"}]'
            print_status "Database PV $PV_NAME reclaimed"
        fi
    fi
fi

# Reclaim bacon8-uploads PV (manual storage)
if kubectl get pv bacon8-uploads-local-pv &> /dev/null; then
    PV_STATUS=$(kubectl get pv bacon8-uploads-local-pv -o jsonpath='{.status.phase}')
    
    if [ "$PV_STATUS" = "Released" ]; then
        # For manual storage class, we need to delete and recreate both PV and PVC
        echo "🔄 Recreating bacon8-uploads PV (manual storage class)..."
        kubectl delete pv bacon8-uploads-local-pv
        # PV will be recreated by kustomize
        print_status "Bacon8 uploads PV will be recreated"
    fi
fi

# Reclaim bacon8-models PV (manual storage)
if kubectl get pv bacon8-models-local-pv &> /dev/null; then
    PV_STATUS=$(kubectl get pv bacon8-models-local-pv -o jsonpath='{.status.phase}')

    if [ "$PV_STATUS" = "Released" ]; then
        # For manual storage class, delete and recreate (same as uploads)
        kubectl delete pv bacon8-models-local-pv
        # PV will be recreated by kustomize
        print_status "Bacon8 models PV will be recreated"
    fi
fi

# Reclaim bacon8-releases PV (launcher client blobs, manual storage).
# Same story as uploads/models: deleting the namespace above leaves the PV
# "Released" and still bound to the claim that no longer exists, so the new
# claim sits Pending forever and bacon8-web never schedules. The data is on
# the hostPath and survives the PV object being deleted and re-created.
if kubectl get pv bacon8-releases-local-pv &> /dev/null; then
    PV_STATUS=$(kubectl get pv bacon8-releases-local-pv -o jsonpath='{.status.phase}')

    if [ "$PV_STATUS" = "Released" ]; then
        kubectl delete pv bacon8-releases-local-pv
        print_status "Bacon8 releases PV will be recreated"
    fi
fi

# Check if required namespaces exist or create them
echo "📦 Setting up namespaces..."
kubectl create namespace bacon8 --dry-run=client -o yaml | kubectl apply -f -
print_status "Namespaces ready"

if [ -n "$TUNNEL_TOKEN" ]; then
  printf '{"apiVersion":"v1","kind":"Secret","metadata":{"name":"cloudflared-token","namespace":"bacon8"},"type":"Opaque","data":{"token":"%s"}}' "$TUNNEL_TOKEN" \
    | kubectl apply -f - > /dev/null || print_warning "The Cloudflare Tunnel's token didn't come back: make the secret again (k3s/cloudflared/README.md, step 2)"
fi
unset TUNNEL_TOKEN

# Real visitor addresses through a Cloudflare Tunnel (k3s/cloudflared/README.md), once the owner has
# made the tunnel's token secret. Without it, nothing here changes.
if kubectl get secret cloudflared-token -n bacon8 >/dev/null 2>&1; then
  kubectl apply -f k3s/cloudflared/cloudflared.yaml
  kubectl patch configmap ingress-nginx-controller -n ingress-nginx --type merge --patch-file k3s/cloudflared/ingress-nginx-real-ip.yaml
  print_status "Cloudflare Tunnel connectors and nginx's real-address settings applied"
fi

# Restore certificates (Secrets + Cert CRs) BEFORE app deploy to avoid unnecessary re-issuance
LATEST_CERT_BACKUP=$(ls -t "$BACKUP_DIR"/letsencrypt_backup_*.yaml 2>/dev/null | head -1 || true)
if [ -n "$LATEST_CERT_BACKUP" ] && [ -s "$LATEST_CERT_BACKUP" ]; then
    # Improved heuristic: apply if file contains any Certificate kind OR any tls secret references
    if grep -q "kind: Certificate" "$LATEST_CERT_BACKUP" || grep -q "cert-manager.io/v1" "$LATEST_CERT_BACKUP"; then
        echo "🔓 Restoring certificate CRs (and any secrets) from $LATEST_CERT_BACKUP ..."
        if kubectl apply -f "$LATEST_CERT_BACKUP" 2>/dev/null; then
            print_status "Certificate CRs restored (cert-manager will reconcile secrets)"
        else
            print_warning "Validation/apply failed once; retrying with --validate=false"
            if kubectl apply --validate=false -f "$LATEST_CERT_BACKUP"; then
                print_status "Certificate CRs restored (validation disabled)"
            else
                print_warning "Failed to apply $LATEST_CERT_BACKUP; continuing"
            fi
        fi
    elif grep -q "tls.crt" "$LATEST_CERT_BACKUP" || grep -q "tls.key" "$LATEST_CERT_BACKUP"; then
        # Covers newly added 'Additional TLS Secrets' section
        echo "🔓 Restoring TLS secrets from $LATEST_CERT_BACKUP ..."
        if kubectl apply -f "$LATEST_CERT_BACKUP" 2>/dev/null; then
            print_status "TLS secrets restored"
        else
            print_warning "TLS secret apply failed; retrying with --validate=false"
            kubectl apply --validate=false -f "$LATEST_CERT_BACKUP" && print_status "TLS secrets restored (validation disabled)" || print_warning "Failed to apply TLS secrets; continuing"
        fi
    else
        print_warning "Certificate backup $LATEST_CERT_BACKUP has no Certificate CRs or TLS data; skipping restore"
    fi
else
    print_warning "No prior certificate backup found to restore"
fi

# Deploy the application (after restoring cert data)
echo "🚀 Deploying Bacon8 application..."

# If we have a preserved database PVC, restore it BEFORE deploying
if [ -f "$BACKUP_DIR/postgres-pvc-backup.yaml" ]; then
    PV_NAME=$(grep "volumeName:" "$BACKUP_DIR/postgres-pvc-backup.yaml" | awk '{print $2}')
    
    if [ -n "$PV_NAME" ] && kubectl get pv "$PV_NAME" &> /dev/null; then
        echo "🔄 Restoring preserved database PVC..."
        
        # Create a clean PVC manifest that will bind to the existing PV
        STORAGE_CLASS=$(kubectl get pv "$PV_NAME" -o jsonpath='{.spec.storageClassName}')
        STORAGE_SIZE=$(kubectl get pv "$PV_NAME" -o jsonpath='{.spec.capacity.storage}')
        
        cat > "$BACKUP_DIR/postgres-pvc-clean.yaml" <<EOF
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: postgres-pvc
  namespace: bacon8
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: ${STORAGE_SIZE}
  storageClassName: ${STORAGE_CLASS}
  volumeName: ${PV_NAME}
EOF
        
        # Apply the cleaned PVC - it will bind to the existing PV
        kubectl apply -f "$BACKUP_DIR/postgres-pvc-clean.yaml"
        
        # Wait for it to bind
        echo "⏳ Waiting for PVC to bind to preserved PV..."
        for i in {1..30}; do
            PVC_STATUS=$(kubectl get pvc postgres-pvc -n bacon8 -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
            if [ "$PVC_STATUS" = "Bound" ]; then
                print_status "Database PVC restored and bound to existing data"
                break
            fi
            echo -n "."
            sleep 2
        done
        echo ""
        
        # Clean up temp file
        rm -f "$BACKUP_DIR/postgres-pvc-clean.yaml"
    fi
fi

# Deploy with server-side apply to handle existing PVC gracefully
kubectl apply --server-side=true --force-conflicts -k k3s/overlays/prod/
print_status "Bacon8 deployed"
# The plugins' settings (docs/games-platform.md, "Files and settings"): every plugins/<slug>/k3s/hub-env.yaml is a part of the one
# ConfigMap bacon8-plugins. Server-side and under the plugin's own name, so that each adds its keys to the others'. The pods
# that are coming up now may miss them; the restart further down doesn't.
for settings in plugins/*/k3s/hub-env.yaml; do
    [ -f "$settings" ] || continue
    slug=$(basename "$(dirname "$(dirname "$settings")")")
    kubectl apply --server-side=true --force-conflicts --field-manager="plugin-$slug" -f "$settings"
    print_status "Plugin $slug settings applied"
done
# Plugins that ship Kubernetes manifests (BACON8.md §9): plugins/<slug>/k3s/
# with a kustomization.yaml, plus an optional gitignored secrets.yaml beside it.
for plugin_k3s in plugins/*/k3s; do
    [ -f "$plugin_k3s/kustomization.yaml" ] || continue
    kubectl apply -k "$plugin_k3s"
    for secrets in "$plugin_k3s"/*secrets.yaml; do
        [ -f "$secrets" ] && kubectl apply -f "$secrets"
    done
    print_status "Plugin $(basename "$(dirname "$plugin_k3s")") manifests applied"
done
# Check if bacon8-uploads-pvc is bound (manual storage class can be finicky)
echo "⏳ Checking bacon8-uploads-pvc binding..."
for i in {1..10}; do
    UPLOADS_PVC_STATUS=$(kubectl get pvc bacon8-uploads-pvc -n bacon8 -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$UPLOADS_PVC_STATUS" = "Bound" ]; then
        print_status "Bacon8 uploads PVC is bound"
        break
    elif [ "$UPLOADS_PVC_STATUS" = "Pending" ]; then
        if [ $i -eq 10 ]; then
            echo "⚠️  Bacon8 uploads PVC stuck in Pending, attempting fix..."
            # Delete and recreate both PV and PVC for manual storage class
            kubectl delete pvc bacon8-uploads-pvc -n bacon8 --force --grace-period=0 2>/dev/null || true
            sleep 2
            kubectl delete pv bacon8-uploads-local-pv --force --grace-period=0 2>/dev/null || true
            sleep 2
            kubectl apply -f k3s/base/bacon8-uploads-pv.yaml
            kubectl apply -f k3s/base/bacon8-uploads-pvc.yaml
            sleep 3
            print_status "Bacon8 uploads PV/PVC recreated"
        fi
    fi
    echo -n "."
    sleep 2
done
echo ""

# Check if bacon8-models-pvc is bound (manual storage class can be finicky)
echo "⏳ Checking bacon8-models-pvc binding..."
for i in {1..10}; do
    MODELS_PVC_STATUS=$(kubectl get pvc bacon8-models-pvc -n bacon8 -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$MODELS_PVC_STATUS" = "Bound" ]; then
        print_status "Bacon8 models PVC is bound"
        break
    elif [ "$MODELS_PVC_STATUS" = "Pending" ]; then
        if [ $i -eq 10 ]; then
            echo "⚠️  Bacon8 models PVC stuck in Pending, attempting fix..."
            # Delete and recreate both PV and PVC for manual storage class
            kubectl delete pvc bacon8-models-pvc -n bacon8 --force --grace-period=0 2>/dev/null || true
            sleep 2
            kubectl delete pv bacon8-models-local-pv --force --grace-period=0 2>/dev/null || true
            sleep 2
            kubectl apply -f k3s/base/bacon8-models-pv.yaml
            kubectl apply -f k3s/base/bacon8-models-pvc.yaml
            sleep 3
            print_status "Bacon8 models PV/PVC recreated"
        fi
    fi
    echo -n "."
    sleep 2
done
echo ""

# Check if bacon8-releases-pvc is bound (same manual-storage quirk as above)
echo "⏳ Checking bacon8-releases-pvc binding..."
for i in {1..10}; do
    RELEASES_PVC_STATUS=$(kubectl get pvc bacon8-releases-pvc -n bacon8 -o jsonpath='{.status.phase}' 2>/dev/null || echo "")
    if [ "$RELEASES_PVC_STATUS" = "Bound" ]; then
        print_status "Bacon8 releases PVC is bound"
        break
    elif [ "$RELEASES_PVC_STATUS" = "Pending" ]; then
        if [ $i -eq 10 ]; then
            echo "⚠️  Bacon8 releases PVC stuck in Pending, attempting fix..."
            kubectl delete pvc bacon8-releases-pvc -n bacon8 --force --grace-period=0 2>/dev/null || true
            sleep 2
            kubectl delete pv bacon8-releases-local-pv --force --grace-period=0 2>/dev/null || true
            sleep 2
            kubectl apply -f k3s/base/bacon8-releases-pv.yaml
            kubectl apply -f k3s/base/bacon8-releases-pvc.yaml
            sleep 3
            print_status "Bacon8 releases PV/PVC recreated"
        fi
    fi
    echo -n "."
    sleep 2
done
echo ""

# FORCE A ROLLOUT. THE APPLY ABOVE DOES NOT CAUSE ONE.
#
# `bacon8:prod` is a MUTABLE tag. Every run rebuilds the image under the
# same name, so the Deployment spec kubectl apply produces is byte-identical to
# the one already in the cluster - and an apply that changes nothing restarts
# nothing. The freshly built image sits in the image store, unused, while the
# old pods keep serving the old code.
#
# Everything about the deploy LOOKS successful when this happens: the build
# says it succeeded, the apply says configured, the health check passes. The
# only symptom is that the change you just deployed is not there, which sends
# you looking at the change instead of at the deploy. That cost most of a night
# chasing a `force_ssl` fix that had been built four times and never once run.
#
# deploy-game.sh has always done this (see set_live_image); this is the same
# guard for the web image. `rollout restart` stamps a timestamp annotation on
# the pod template, which is a real spec change, so Kubernetes cycles the pods
# and they pull the current `bacon8:prod`.
#
# The `rollout status` is not decoration: without it the wait below can pass
# against the OUTGOING pods, which are still available, and the script would
# report success before the new code was serving anything.
echo "🔄 Restarting Bacon8 pods to pick up the new image..."
kubectl rollout restart deployment/bacon8-web -n bacon8
kubectl rollout status deployment/bacon8-web -n bacon8 --timeout=300s
print_status "Bacon8 pods are running the freshly built image"
SITE=up
[ -z "$NAMESPACE_EXISTS" ] || print_status "The site was down for $(minutes $((SECONDS - DOWN_SINCE))) at the most"

# Wait for deployment to be ready
echo "⏳ Waiting for deployment to be ready..."
kubectl wait --for=condition=available --timeout=300s deployment/bacon8-web -n bacon8
kubectl wait --for=condition=available --timeout=300s deployment/postgres -n bacon8
print_status "Deployments are ready"

# Import database if backup exists AND database is empty (fresh install)
if [ -d "$BACKUP_DIR" ] && ls "$BACKUP_DIR"/db_backup_*.sql 1> /dev/null 2>&1; then
    if ! kubectl get deployment -n bacon8 postgres &>/dev/null; then
        print_warning "Postgres deployment not found, skipping database import."
    else
        POD_NAME=$(kubectl get pods -n bacon8 -l app=postgres -o jsonpath="{.items[0].metadata.name}")
        
        # Check if database has data (check if users table has rows)
        USER_COUNT=$(kubectl exec -n bacon8 "$POD_NAME" -- env PGPASSWORD="$PGPASSWORD" psql -U "$DB_USER" -h db -d "$DB_NAME" -t -c "SELECT COUNT(*) FROM users;" 2>/dev/null | tr -d ' ' || echo "0")
        
        if [ "$USER_COUNT" = "0" ]; then
            echo "📥 Database is empty, importing from backup..."
            LATEST_BACKUP=$(ls -t "$BACKUP_DIR"/db_backup_*.sql | head -1)
            
            # Scale down Bacon8 pods to disconnect from database
            echo "📉 Scaling down Bacon8 pods to release database connections..."
            SITE=down
            kubectl scale deployment bacon8-web --replicas=0 -n bacon8
            kubectl wait --for=delete pod -l app=bacon8-web -n bacon8 --timeout=120s
            
            # Wait a bit for connections to close
            sleep 5
            
            # Terminate remaining connections and drop database
            echo "🗑️ Dropping existing database for clean restore..."
            kubectl exec -n bacon8 "$POD_NAME" -- env PGPASSWORD="$PGPASSWORD" psql -U "$DB_USER" -h db -d postgres -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '$DB_NAME' AND pid <> pg_backend_pid();"
            kubectl exec -n bacon8 "$POD_NAME" -- env PGPASSWORD="$PGPASSWORD" psql -U "$DB_USER" -h db -d postgres -c "DROP DATABASE IF EXISTS $DB_NAME;"
            kubectl exec -n bacon8 "$POD_NAME" -- env PGPASSWORD="$PGPASSWORD" psql -U "$DB_USER" -h db -d postgres -c "CREATE DATABASE $DB_NAME;"
            
            # Import the backup
            cat "$LATEST_BACKUP" | kubectl exec -i -n bacon8 "$POD_NAME" -- env PGPASSWORD="$PGPASSWORD" psql -U "$DB_USER" -h db -d "$DB_NAME"
            print_status "Database imported from $LATEST_BACKUP"

            # The games database goes with it: a site restored without its games
            # data would point at characters and releases that do not exist.
            LATEST_GAMES_BACKUP=$(ls -t "$BACKUP_DIR"/games_backup_*.sql 2>/dev/null | head -1 || true)
            if [ -n "$LATEST_GAMES_BACKUP" ]; then
                kubectl exec -n bacon8 "$POD_NAME" -- env PGPASSWORD="$PGPASSWORD" psql -U "$DB_USER" -h db -d postgres -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '$GAMES_DB_NAME' AND pid <> pg_backend_pid();"
                kubectl exec -n bacon8 "$POD_NAME" -- env PGPASSWORD="$PGPASSWORD" psql -U "$DB_USER" -h db -d postgres -c "DROP DATABASE IF EXISTS $GAMES_DB_NAME;"
                kubectl exec -n bacon8 "$POD_NAME" -- env PGPASSWORD="$PGPASSWORD" psql -U "$DB_USER" -h db -d postgres -c "CREATE DATABASE $GAMES_DB_NAME;"
                cat "$LATEST_GAMES_BACKUP" | kubectl exec -i -n bacon8 "$POD_NAME" -- env PGPASSWORD="$PGPASSWORD" psql -U "$DB_USER" -h db -d "$GAMES_DB_NAME"
                print_status "Games database imported from $LATEST_GAMES_BACKUP"
            else
                print_warning "No games_backup_*.sql found - the games database starts empty"
            fi
            
            # The backup is from before this deploy, so it lacks the migrations that are new in it, and the pods wait for those.
            # db-init ran on the empty database: once more, on the restored one.
            echo "🔄 Migrating the restored databases..."
            kubectl delete job db-init -n bacon8 --ignore-not-found
            kubectl apply --server-side=true --force-conflicts -k k3s/overlays/prod/
            kubectl wait --for=condition=complete --timeout=600s job/db-init -n bacon8

            # Scale Bacon8 pods back up
            echo "📈 Scaling Bacon8 pods back up..."
            kubectl scale deployment bacon8-web --replicas=2 -n bacon8
            kubectl wait --for=condition=available --timeout=300s deployment/bacon8-web -n bacon8
            SITE=up
        else
            print_status "Database already has data ($USER_COUNT users), skipping import to preserve existing data"
        fi
    fi
fi

# (Old post-deploy restore removed; restoration now occurs before application deployment)

# Check pod status
echo "📊 Checking pod status..."
kubectl get pods -n bacon8

# Check ingress status
echo "🌐 Checking ingress status..."
kubectl get ingress -n bacon8

# Get external IP
echo "🔗 Getting external access information..."
EXTERNAL_IP=$(kubectl get svc -n ingress-nginx ingress-nginx-controller -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || echo "pending")
if [ "$EXTERNAL_IP" != "pending" ] && [ "$EXTERNAL_IP" != "" ]; then
    print_status "External IP: $EXTERNAL_IP"
else
    print_warning "External IP is still pending. Check your LoadBalancer service."
fi

# Test health endpoint (if accessible)
echo "🏥 Testing health endpoint..."
if kubectl get pods -n bacon8 -l app=bacon8-web --field-selector=status.phase=Running | grep -q bacon8-web; then
    # Port forward to test health endpoint
    kubectl port-forward -n bacon8 svc/bacon8-web 8080:80 &
    PF_PID=$!
    sleep 3
    
    if curl -s http://localhost:8080/health > /dev/null; then
        print_status "Health endpoint is responding"
    else
        print_warning "Health endpoint not responding yet"
    fi
    
    kill $PF_PID 2>/dev/null || true
fi

echo "🧹 Removing what the build left behind..."
bash scripts/docker-tidy.sh || true

print_status "Deploy finished in $(minutes $SECONDS)"

cat << 'ASCIIART'
⢠⡄⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠈⠙⠶⣀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⣠⠓
⠀⠀⠀⠈⠙⠲⢤⣀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢀⡼⠉⠀
⠀⠀⠛⠤⣠⡀⠀⠀⠉⠑⠳⠤⣀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⣀⡴⠋⣁⡴⠃
⠀⠀⠀⠀⠀⠈⠉⠀⠀⠀⠀⢀⠈⠙⢄⡀⠀⠀⠀⠀⠀⠀⠀⠀⢀⣠⠤⠤⡴⠂⠀⠀⠀⠀⢀⡤⡖⠉⠀⠖⠞⠁⢀⠀
⠀⠀⠀⠠⠤⣀⡀⠀⠀⠀⠀⢸⡀⠀⠀⠹⣆⠀⠀⠀⠀⠀⢀⣬⣠⠁⢀⠾⠉⠀⠀⠀⢀⣶⠋⠀⣧⢀⠀⣠⠤⠖⠉⠀
⠀⠀⠀⠀⠀⠉⠑⠒⠆⠀⠀⠸⡇⠀⠀⠀⠹⡦⠀⠀⠀⠀⠊⢩⠘⠀⢸⢀⠀⠀⠀⠀⣸⠉⠀⢠⡻⠈⠀⢋⣀⡤⠀⠀
⠀⠀⠀⠀⠀⠤⣀⣀⡀⠀⠀⠀⢳⠀⠀⠀⠀⠉⢧⣄⠀⢀⡀⡨⠀⠀⠀⢳⡄⠀⠀⣴⠃⠀⢀⣾⠁⠀⠘⠉⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠈⠙⠀⣀⠈⣧⣄⠀⠀⠀⠀⠑⠶⣀⣀⡀⠀⠀⠀⠀⢯⠶⠉⠀⢀⢀⡾⠈⠘⠚⠒⡤⠄⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⢤⠒⠊⠉⠁⠀⠈⠱⣄⡄⠀⠀⠀⠀⠀⠈⠁⠀⠀⠀⠀⢸⡆⣠⣠⠶⢫⣀⠋⠒⣴⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢀⠤⠚⠀⡀⠀⠉⠓⠒⠤⠤⠤⠴⠀⠀⠀⠀⠀⢸⡄⠈⠸⢤⠈⠉⢦⡠⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠾⠁⠀⠀⡴⠋⠀⢠⡆⠀⢀⠀⠀⡗⠀⠀⠀⠀⢠⢯⡙⢧⡄⠀⢷⡦⠀⠁⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠾⠃⢀⡴⠋⠀⡰⠏⠀⡞⠎⢰⢄⢀⣰⡟⠈⢲⡄⠹⠓⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠘⠁⠀⠘⠁⢀⠞⠀⠀⢸⡯⡟⠹⢶⣄⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⣠⠛⠀⣠⠞⠋⠀⡱⡱⠀⠘⠑⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢀⡼⠉⠀⣼⠉⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀Bacon8⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⡞⡀⠀⢰⡁⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀Live⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⣸⡄⣿⠀⠌⡇⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢻⠃⡏⠀⢹⠁⠀⢠⠶⠓⢧⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠘⡆⢹⠀⠀⢧⡀⡀⠀⢀⡼⠂⢀⠀⠀⠀⡴⠛⠉⠉⢦⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢹⣌⢧⣄⣰⠮⣩⠍⠉⠀⣠⠞⠂⠀⠀⢫⣤⣠⠀⣸⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠱⡎⠛⣷⣝⠶⢏⣩⣍⣁⣠⠀⠀⠀⠀⠀⠀⢠⡇⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢳⠀⠙⢻⣦⡈⠿⣍⣍⡉⠀⠀⠀⠀⣀⡠⠎⠁⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢧⠀⠀⠉⢫⣄⠈⠳⣈⠉⠉⠉⠉⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⢸⠀⠀⠀⠀⠩⡆⠀⠹⡄⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠘⠂⠀⠀⠀⠀⣹⡄⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠈⠁⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀
ASCIIART
