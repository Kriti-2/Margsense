#!/usr/bin/env bash
# Build and launch MargSense production containers on the Azure VM.
# Run from the repository root: bash deploy/azure/deploy.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$REPO_ROOT"

ENV_FILE="$REPO_ROOT/.env.azure"
COMPOSE_FILE="$REPO_ROOT/docker-compose.azure.yml"
CSV_FILE="$REPO_ROOT/jan to may police violation_anonymized791b166 (2).csv"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "ERROR: $ENV_FILE not found."
  echo "Copy deploy/azure/.env.azure.example to .env.azure and fill in your secrets/IP first."
  exit 1
fi

if grep -q "CHANGE_ME" "$ENV_FILE"; then
  echo "ERROR: $ENV_FILE still contains CHANGE_ME placeholders. Replace them before deploying."
  exit 1
fi

if [[ ! -f "$CSV_FILE" ]]; then
  echo "WARNING: Dataset CSV not found at $CSV_FILE"
  echo "         The backend will fall back to seeded mock data unless you upload the CSV."
fi

echo "==> Building and starting MargSense stack..."
docker compose -f "$COMPOSE_FILE" --env-file "$ENV_FILE" up -d --build --remove-orphans

echo "==> Waiting for API health check (up to 180s while loading dataset)..."
for i in $(seq 1 36); do
  if curl -fsS http://127.0.0.1:8000/health >/dev/null 2>&1; then
    echo "    API is healthy!"
    curl -fsS http://127.0.0.1:8000/health
    echo ""
    docker compose -f "$COMPOSE_FILE" --env-file "$ENV_FILE" ps
    exit 0
  fi
  sleep 5
done

echo "ERROR: API did not become healthy in time. Check logs with:"
echo "  docker compose -f docker-compose.azure.yml --env-file .env.azure logs -f api"
exit 1

