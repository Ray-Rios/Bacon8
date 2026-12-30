#!/bin/bash

cd "$(dirname "${BASH_SOURCE[0]}")/.."  # run from the repository root, whatever the caller's directory
# Sync 3D models from Windows host to Kubernetes
# This script pushes local models to the Docker VM
#
# Usage: ./scripts/sync-models-to-k8s.sh                  sends every model; deletes nothing there
#        ./scripts/sync-models-to-k8s.sh --extra          lists what only the live site has, changes nothing
#        ./scripts/sync-models-to-k8s.sh --remove-extra   lists it, brings a copy here, asks, then removes it there
#
# What only the live site has is mostly models we stopped using: the sync never deletes. World/Zones is never touched or
# listed: Bacon World's server makes those files there, and they are nowhere else.

set -e

MODE="${1:-send}"
case "$MODE" in
    send|--extra|--remove-extra) ;;
    -h|--help) sed -n '4,13p' "scripts/$(basename "$0")" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $MODE (--extra, --remove-extra, or nothing)"; exit 2 ;;
esac

NAMESPACE="bacon8"
LOCAL_MODELS_DIR="./priv/static/models"

if [ "$MODE" = send ]; then
    echo "🔄 Syncing 3D models from Windows to Kubernetes..."
    echo "=================================================="
fi

# Check if local models directory exists
if [ ! -d "$LOCAL_MODELS_DIR" ]; then
    echo "❌ Error: $LOCAL_MODELS_DIR directory not found"
    exit 1
fi

# Get a running bacon8 pod
POD=$(kubectl get pod -n $NAMESPACE -l app=bacon8-web -o jsonpath='{.items[0].metadata.name}')

if [ -z "$POD" ]; then
    echo "❌ Error: No bacon8-web pod found"
    exit 1
fi

echo "📦 Using pod: $POD"

if [ "$MODE" != send ]; then
    export MSYS_NO_PATHCONV=1   # Git Bash would turn /app/... into a Windows path
    LIVE_DIR=/app/priv/static/models
    HERE=$(mktemp); THERE=$(mktemp); trap 'rm -f "$HERE" "$THERE"' EXIT
    LIST="tmp/models_only_live.txt"; mkdir -p tmp
    (cd "$LOCAL_MODELS_DIR" && find . -type f) | sed 's#^\./##' | LC_ALL=C sort > "$HERE"
    kubectl exec -n $NAMESPACE "$POD" -c bacon8 -- sh -c "cd $LIVE_DIR && find . -type f" | sed 's#^\./##' | grep -v '^World/Zones/' | LC_ALL=C sort > "$THERE"
    LC_ALL=C comm -13 "$HERE" "$THERE" > "$LIST"
    N=$(wc -l < "$LIST"); N_HERE=$(wc -l < "$HERE"); N_THERE=$(wc -l < "$THERE")
    echo "Here: $((N_HERE)) files. On the live site: $((N_THERE)), without World/Zones. Only there: $((N))."
    [ "$N" -eq 0 ] && { echo "✅ Nothing to remove."; exit 0; }
    echo ""
    awk -F/ '{ k = (NF > 2) ? $1 "/" $2 : (NF > 1 ? $1 : "(top)"); n[k]++ } END { for (k in n) printf "%6d  %s\n", n[k], k }' "$LIST" | sort -rn
    echo ""
    echo "📄 The whole list: $LIST"
    [ "$MODE" = --extra ] && { echo "Nothing was changed. To remove them: $0 --remove-extra"; exit 0; }

    # A folder that isn't all here (a checkout without the models, a build half done) would make everything "extra"
    if [ $((N * 2)) -gt "$N_THERE" ]; then
        echo "❌ That is more than half of what the site has: is $LOCAL_MODELS_DIR complete? Nothing was removed."
        exit 1
    fi

    COPY="tmp/models_only_live_$(date +%Y-%m-%d_%H%M).tar"
    echo "⬇️  Bringing a copy of them here first: $COPY"
    kubectl exec -i -n $NAMESPACE "$POD" -c bacon8 -- sh -c "cd $LIVE_DIR"' && set -- && while IFS= read -r f; do set -- "$@" "./$f"; done && tar cf - "$@"' < "$LIST" > "$COPY" || true
    GOT=$(tar tf "$COPY" 2>/dev/null | grep -vc '/$' || true)
    if [ "$GOT" -ne "$N" ]; then
        echo "❌ The copy has $GOT of $((N)) files. Nothing was removed."
        rm -f "$COPY"
        exit 1
    fi

    printf 'Remove these %d files from the live site? Type "remove": ' "$N"
    read -r ANSWER || ANSWER=""
    [ "$ANSWER" = remove ] || { echo "Nothing was removed."; exit 1; }
    kubectl exec -i -n $NAMESPACE "$POD" -c bacon8 -- sh -c "cd $LIVE_DIR"' && while IFS= read -r f; do
        case "$f" in ""|/*|*..*|World/Zones/*) echo "left alone: $f"; continue ;; esac
        rm -f -- "$f"
    done' < "$LIST"
    LEFT=$(kubectl exec -n $NAMESPACE "$POD" -c bacon8 -- sh -c "cd $LIVE_DIR && find . -type f" | sed 's#^\./##' | LC_ALL=C sort | LC_ALL=C comm -12 - "$LIST" | wc -l)
    [ "$LEFT" -eq 0 ] || { echo "❌ $((LEFT)) of them are still there."; exit 1; }
    echo "✅ $((N)) files removed. To put them back: tar xf $COPY -C $LOCAL_MODELS_DIR, then this script without an option."
    echo "   Delete the copy once the site has been looked at."
    exit 0
fi

# Measure the models directory so the time estimate reflects reality
SIZE_KB=$(du -sk "$LOCAL_MODELS_DIR" | cut -f1)
SIZE_MB=$((SIZE_KB / 1024))
if [ "$SIZE_MB" -ge 1024 ]; then
    SIZE_HUMAN="$((SIZE_MB / 1024)).$(( (SIZE_MB % 1024) * 10 / 1024 ))GB"
else
    SIZE_HUMAN="${SIZE_MB}MB"
fi
# Rough throughput observed: ~4-9 MB/s (tar+gzip piped through kubectl exec)
MIN_MINUTES=$(( SIZE_MB / 540 ))        # ~9 MB/s
MAX_MINUTES=$(( SIZE_MB / 260 + 1 ))    # ~4.3 MB/s
if [ "$MIN_MINUTES" -lt 1 ]; then
    ETA="under $MAX_MINUTES minute(s)"
else
    ETA="$MIN_MINUTES-$MAX_MINUTES minutes"
fi

echo "⬆️  Uploading models (${SIZE_HUMAN}, this may take ~${ETA})..."
cd "$LOCAL_MODELS_DIR" && tar czf - . | kubectl exec -i -n $NAMESPACE $POD -- sh -c '
    mkdir -p /app/priv/static/models && cd /app/priv/static/models && tar xzf -
'

echo ""
echo "✅ Sync complete!"
echo "📁 Models pushed from: $(pwd)"
