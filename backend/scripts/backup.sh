#!/bin/sh
# Respaldo diario de Postgres (ponlo en cron del VPS):
#   0 3 * * * /ruta/backend/scripts/backup.sh
# Guarda 14 días en ./backups. Copia esa carpeta fuera del VPS (rclone, etc.).
set -eu
cd "$(dirname "$0")/.."
mkdir -p backups
docker compose exec -T db pg_dump -U budgetfy -Fc budgetfy > "backups/budgetfy-$(date +%F).dump"
find backups -name 'budgetfy-*.dump' -mtime +14 -delete
