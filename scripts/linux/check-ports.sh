#!/usr/bin/env bash
# Falla si algún contenedor publica puertos fuera de loopback (127.0.0.1 o [::1]).
set -euo pipefail

if ! docker info >/dev/null 2>&1; then
  echo "ERROR: Docker no está disponible; no se pueden verificar los puertos." >&2
  exit 1
fi

bad=$(docker ps --format '{{.Names}} {{.Ports}}' | tr ',' '\n' \
  | grep -E -- '->' \
  | grep -vE -- '(127\.0\.0\.1|\[::1\]):[0-9-]+->' || true)

if [ -n "$bad" ]; then
  echo "ERROR: puertos publicados fuera de loopback:"
  echo "$bad"
  exit 1
fi
echo "OK: todos los puertos publicados están en loopback"
