#!/bin/sh
# Levanta un Postgres desechable en Docker para las pruebas:
#   ./scripts/test-db.sh
#   TEST_DATABASE_URL=postgres://postgres:test@localhost:55432/postgres?sslmode=disable go test ./...
set -eu
docker rm -f budgetfy-test-db >/dev/null 2>&1 || true
docker run -d --name budgetfy-test-db -e POSTGRES_PASSWORD=test -p 55432:5432 postgres:17-alpine >/dev/null
echo "Postgres de prueba en localhost:55432 (usuario postgres, clave test)"
