#!/usr/bin/env bash
# deploy.sh — Build and push the VisualizedAlgorithms image, then update the live container.
#
# The site runs as the `visualizedsorting` service of the compose project in
# /opt/nginx-proxy on the home server, behind Nginx Proxy Manager. The server pulls the
# image from Docker Hub; Watchtower would also pick it up within ~30 minutes, but this
# script updates it straight away and checks the result.
#
# Override with env vars, e.g.: SERVER=other-host DOCKER="sudo docker" ./deploy.sh

set -euo pipefail

SERVER="${SERVER:-192.168.0.200}"
COMPOSE_DIR="${COMPOSE_DIR:-/opt/nginx-proxy}"
SERVICE="${SERVICE:-visualizedsorting}"
IMAGE="${IMAGE:-aalatyyat/visualizedsorting}"
PLATFORMS="${PLATFORMS:-linux/amd64,linux/arm64}"
SITE_URL="${SITE_URL:-https://visualizedalgorithms.org/}"
DOCKER="${DOCKER:-docker}"

step() { echo -e "\n\033[0;36m==> $1\033[0m"; }
die()  { echo -e "\n\033[0;31m[FAILED] $1\033[0m" >&2; exit 1; }

# ── 1. Build and push ────────────────────────────────────────────────────────
step "Building $IMAGE:latest ($PLATFORMS) and pushing to Docker Hub..."
$DOCKER buildx build \
  --platform "$PLATFORMS" \
  -t "$IMAGE:latest" \
  -f Dockerfile \
  . --push || die "docker build/push failed"

# ── 2. Update the container on the server ────────────────────────────────────
# The previous image is kept under a dated tag so a rollback is one `docker tag` away.
BACKUP_TAG="bak-$(date +%Y%m%d-%H%M)"
step "Updating '$SERVICE' on $SERVER (previous image kept as $IMAGE:$BACKUP_TAG)..."
ssh "$SERVER" "set -e
  docker tag $IMAGE:latest $IMAGE:$BACKUP_TAG
  cd $COMPOSE_DIR
  docker compose pull $SERVICE
  docker compose up -d $SERVICE
  sleep 4
  docker ps --filter name=$SERVICE --format '{{.Names}}: {{.Status}}'" \
  || die "updating the container on $SERVER failed"

# ── 3. Verify ────────────────────────────────────────────────────────────────
step "Checking $SITE_URL ..."
code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "$SITE_URL" || true)"
[ "$code" = "200" ] || die "$SITE_URL returned HTTP $code"

echo -e "\n\033[0;32m[DONE] Deployed; $SITE_URL returns 200.\033[0m"
