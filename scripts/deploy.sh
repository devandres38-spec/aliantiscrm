#!/usr/bin/env bash
# ============================================================
# Aliantis CRM — Despliegue / Actualización / Rollback (Docker)
#
# Uso:
#   ./scripts/deploy.sh              # pull + backup tag + build + up + healthcheck
#   ./scripts/deploy.sh --no-pull    # build + up + healthcheck (sin git pull)
#   ./scripts/deploy.sh rollback     # vuelve a la imagen anterior (aliantiscrm:previous)
# ============================================================
set -euo pipefail

COMPOSE_FILE="docker-compose.prod.yml"
ENV_FILE=".env.production"
IMAGE_NAME="aliantiscrm"
ACTION="deploy"
DO_PULL=true

for arg in "$@"; do
  case "$arg" in
    rollback) ACTION="rollback" ;;
    --no-pull) DO_PULL=false ;;
    -h|--help)
      sed -n '2,9p' "$0"
      exit 0
      ;;
    *)
      echo "Argumento desconocido: $arg" >&2
      exit 1
      ;;
  esac
done

if [[ ! -f "$ENV_FILE" ]]; then
  echo "ERROR: No existe $ENV_FILE. Copia .env.production.example y completa los valores." >&2
  exit 1
fi

if grep -qE "REEMPLAZAR_|your-service-role-key|your-64-char-hex-key|your-meta-app-secret" "$ENV_FILE"; then
  echo "ERROR: $ENV_FILE todavía contiene valores de ejemplo (REEMPLAZAR_* / your-*)." >&2
  exit 1
fi

HOST_PORT="$(grep -E '^HOST_PORT=' "$ENV_FILE" | tail -n1 | cut -d'=' -f2- | tr -d '\r\"'\'' ' || true)"
HOST_PORT="${HOST_PORT:-3000}"

TUNNEL_TOKEN_VAL="$(grep -E '^CLOUDFLARED_TUNNEL_TOKEN=' "$ENV_FILE" | tail -n1 | cut -d'=' -f2- | tr -d '\r\"'\'' ' || true)"
PROFILE_ARGS=()
if [[ -n "$TUNNEL_TOKEN_VAL" ]]; then
  PROFILE_ARGS=(--profile tunnel)
fi

compose() {
  docker compose -f "$COMPOSE_FILE" --env-file "$ENV_FILE" "${PROFILE_ARGS[@]}" "$@"
}

wait_for_health() {
  local url="http://127.0.0.1:${HOST_PORT}/api/health"
  echo "Esperando healthcheck en ${url}..."
  for i in $(seq 1 30); do
    if curl -fsS --max-time 3 "$url" >/dev/null 2>&1; then
      echo "OK: Servicio saludable en ${url}"
      curl -fsS --max-time 3 "$url" && echo ""
      return 0
    fi
    sleep 2
  done
  echo "ERROR: El healthcheck no respondió 200 después de 60s." >&2
  compose logs --tail=60 app >&2 || true
  return 1
}

if [[ "$ACTION" == "rollback" ]]; then
  if ! docker image inspect "${IMAGE_NAME}:previous" >/dev/null 2>&1; then
    echo "ERROR: No existe la imagen ${IMAGE_NAME}:previous para hacer rollback." >&2
    exit 1
  fi
  echo "Revirtiendo a ${IMAGE_NAME}:previous..."
  docker tag "${IMAGE_NAME}:previous" "${IMAGE_NAME}:latest"
  compose up -d --no-build
  wait_for_health
  echo "Rollback completado."
  exit 0
fi

if [[ "$DO_PULL" == true ]]; then
  echo "Actualizando código desde origin/main..."
  git pull --ff-only origin main
fi

if docker image inspect "${IMAGE_NAME}:latest" >/dev/null 2>&1; then
  echo "Guardando imagen actual como ${IMAGE_NAME}:previous (para rollback)..."
  docker tag "${IMAGE_NAME}:latest" "${IMAGE_NAME}:previous"
fi

echo "Construyendo y levantando contenedores..."
compose up -d --build --remove-orphans

wait_for_health
echo "Despliegue completado."
