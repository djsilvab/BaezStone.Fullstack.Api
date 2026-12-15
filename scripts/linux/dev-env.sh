#!/usr/bin/env bash
# Carga el entorno de desarrollo de la API en la sesión actual.
#
# Uso:
#   source scripts/linux/dev-env.sh
#
# Qué hace:
#   - Lee .env (KEY=VALUE) con un parser propio, sin ejecutarlo como shell.
#   - Exporta MSSQL_SA_PASSWORD.
#   - Genera AppSettings__Token si no existe ya en la sesión.
#   - Construye ConnectionStrings__ClienteConnection.
#   - Define ASPNETCORE_ENVIRONMENT y ASPNETCORE_URLS si no vienen definidas.
#   - Añade ~/.dotnet/tools al PATH si existe y no está.
#
# Formato soportado en .env: líneas KEY=VALUE, comentarios con #,
# valores opcionalmente entre comillas simples o dobles y prefijo `export `.
# No se admiten comentarios en línea después del valor.

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  echo "Este script debe cargarse en la sesión actual:" >&2
  echo "  source scripts/linux/dev-env.sh" >&2
  exit 1
fi

_dev_env_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
_dev_env_repo="$(cd -- "$_dev_env_dir/../.." && pwd)"
_dev_env_file="$_dev_env_repo/.env"

if [[ ! -f "$_dev_env_file" ]]; then
  echo "No existe $_dev_env_file" >&2
  echo "Créalo con: cp .env.example .env  y edita la contraseña SA." >&2
  return 1
fi

while IFS= read -r _dev_env_line || [[ -n "$_dev_env_line" ]]; do
  _dev_env_line="${_dev_env_line%$'\r'}"
  _dev_env_line="${_dev_env_line#$'\xEF\xBB\xBF'}"
  [[ -z "$_dev_env_line" || "$_dev_env_line" == \#* ]] && continue

  _dev_env_line="${_dev_env_line#export }"
  _dev_env_key="${_dev_env_line%%=*}"
  _dev_env_value="${_dev_env_line#*=}"
  _dev_env_key="${_dev_env_key//[[:space:]]/}"

  # Ignora líneas sin clave válida (comentarios sueltos, basura, etc.).
  [[ "$_dev_env_key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue

  if [[ "$_dev_env_value" == \'*\' && "${#_dev_env_value}" -ge 2 ]]; then
    _dev_env_value="${_dev_env_value:1:${#_dev_env_value}-2}"
  elif [[ "$_dev_env_value" == \"*\" && "${#_dev_env_value}" -ge 2 ]]; then
    _dev_env_value="${_dev_env_value:1:${#_dev_env_value}-2}"
  fi

  export "$_dev_env_key=$_dev_env_value"
done < "$_dev_env_file"

if [[ -z "${MSSQL_SA_PASSWORD:-}" ]]; then
  echo "MSSQL_SA_PASSWORD no está definida en $_dev_env_file" >&2
  return 1
fi

if [[ "$MSSQL_SA_PASSWORD" == *";"* ]]; then
  echo "MSSQL_SA_PASSWORD no debe contener ';' (rompe la cadena de conexión)." >&2
  return 1
fi

if [[ -z "${AppSettings__Token:-}" ]]; then
  if ! command -v openssl >/dev/null 2>&1; then
    echo "Se necesita openssl para generar AppSettings__Token." >&2
    return 1
  fi
  export AppSettings__Token="$(openssl rand -base64 64 | tr -d '\n')"
fi

export ConnectionStrings__ClienteConnection="Server=127.0.0.1,${MSSQL_HOST_PORT:-1433};Database=ClienteDB;User Id=sa;Password=${MSSQL_SA_PASSWORD};TrustServerCertificate=True;MultipleActiveResultSets=true"
export ASPNETCORE_ENVIRONMENT="${ASPNETCORE_ENVIRONMENT:-Development}"
export ASPNETCORE_URLS="${ASPNETCORE_URLS:-http://localhost:5082}"

if [[ -d "$HOME/.dotnet/tools" && ":$PATH:" != *":$HOME/.dotnet/tools:"* ]]; then
  export PATH="$PATH:$HOME/.dotnet/tools"
fi

unset _dev_env_dir _dev_env_repo _dev_env_file _dev_env_line _dev_env_key _dev_env_value

echo "Entorno cargado: ASPNETCORE_ENVIRONMENT=$ASPNETCORE_ENVIRONMENT ASPNETCORE_URLS=$ASPNETCORE_URLS"
