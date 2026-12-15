# RF-04 — API en Linux Mint con SQL Server en Docker

| Campo | Valor |
|---|---|
| Etapa | 4 — Entorno de desarrollo Linux |
| Alcance | `BaezStone.Fullstack.Api`: ejecución local sobre Linux Mint con SQL Server 2022 en Docker; Windows/LocalDB intacto |
| Estado | Implementado y verificado el 2026-12-11 (contenedor `healthy`, 10 migraciones, Swagger 200, JWT 201/200) |
| Fecha del documento | 2026-12-11 |
| Depende de | `RF-01` (clientes), `RF-02` (JWT) |
| Archivos | `compose.yaml`, `.env.example` (versionados); `.env` (local, ignorado por `.gitignore:7`); `scripts/linux/dev-env.sh`; `docs/RF-04-linux-docker.md` |

## 1. Contexto

Linux Mint no tiene SQL Server nativo. La solución es ejecutar **solo la base de datos** en Docker y la API `.NET 6` en el host, de modo que:

- `appsettings.json` no se modifica y Windows sigue usando LocalDB + User Secrets.
- Todo lo específico de Linux entra por variables de entorno (`ConnectionStrings__ClienteConnection`, `AppSettings__Token`).
- El frontend Angular sigue apuntando a `http://localhost:5082`.

El plan original está en `/datos/documentos/opencode_ia/plan_opci_n_a_sql_server_en_docker_api_net_6_en_linux_mint.md`.

Guía didáctica ampliada (conceptos de Docker, permisos, configuración .NET, migraciones y `global.json`): `docs/guia-sqlserver-docker-linux.md`.

## 2. Archivos creados

| Archivo | Contenido |
|---|---|
| `compose.yaml` | Servicio `sqlserver` con `mcr.microsoft.com/mssql/server:2022-latest`, `ACCEPT_EULA`, `MSSQL_PID=Developer`, `MSSQL_MEMORY_LIMIT_MB=2048`, `mem_limit: 3g`, puerto `127.0.0.1:1433` (parametrizado con `MSSQL_BIND_ADDR` y `MSSQL_HOST_PORT`), bind mount `/datos/mssql-data:/var/opt/mssql`, `restart: unless-stopped` y healthcheck con `sqlcmd` |
| `.env.example` | Placeholder `MSSQL_SA_PASSWORD=CambiaEstaPassword#2026`, reglas de contraseña y variables `MSSQL_BIND_ADDR=127.0.0.1` / `MSSQL_HOST_PORT=1433` |
| `.env` | Contraseña SA local; **no se versiona** (`.gitignore:7`) |
| `scripts/linux/dev-env.sh` | Carga `.env` con un parser propio, genera/exporta el token JWT y construye la cadena de conexión; se usa con `source` |
| `scripts/linux/check-ports.sh` | Falla si algún contenedor publica puertos fuera de loopback (`127.0.0.1`/`[::1]`); se ejecuta tras cada `docker compose up` |

Notas del compose:

- El `$$` del healthcheck evita la interpolación de Compose y deja `$MSSQL_SA_PASSWORD` al contenedor.
- Si el healthcheck falla por ruta, en algunas variantes de imagen `sqlcmd` vive en `/opt/mssql-tools/bin/`.

## 3. Requisitos

- Docker Engine + Compose v2 (probado con 29.1.3 / 2.40.3, `data-root` en `/datos/docker`).
- `/etc/docker/daemon.json` con `"ip": "127.0.0.1"` para que cualquier puerto publicado sin IP explícita quede en loopback (defensa en profundidad).
- Runtime .NET 6 y SDK (probado con SDK 6.0.428/10.0.405 y runtime 6.0.36).
- `openssl` para generar el token JWT.
- `sqlcmd` no es necesario en el host: se usa dentro del contenedor.

## 4. Puesta en marcha

```bash
cd /datos/desarrollo/demos/NET/BaezStone.Fullstack.Api

# 1) Variables locales
cp .env.example .env          # editar la contraseña SA
mkdir -p /datos/mssql-data

# 2) Permisos del bind mount (la imagen 2022 corre como uid 10001, no-root)
setfacl -m u:10001:rwx -m d:u:10001:rwx /datos/mssql-data

# 3) Base de datos
docker compose config --quiet
docker compose up -d
docker compose ps             # esperar "Up ... (healthy)"
```

> **Importante:** sin el paso 2, `sqlservr` falla con
> `The system directory [/.system] could not be created ... Permission denied`.
> Alternativas: `sudo chown -R 10001:10001 /datos/mssql-data` o usar un volumen nombrado.

## 5. Migraciones

```bash
# dotnet-ef 6.x (la global 10.x no instala/ejecuta contra net6)
mkdir -p /tmp/opencode/ef-install
cd /tmp/opencode/ef-install
printf '{\n  "sdk": { "version": "6.0.428" }\n}\n' > global.json
dotnet tool install --global dotnet-ef --version 6.0.36
export PATH="$PATH:$HOME/.dotnet/tools"

cd /datos/desarrollo/demos/NET/BaezStone.Fullstack.Api
source scripts/linux/dev-env.sh

# Migraciones (cwd = carpeta del .csproj)
cd BaezStone.Fullstack.Api
dotnet ef database update
```

- `scripts/linux/dev-env.sh` lee `.env` sin ejecutarlo como shell, genera `AppSettings__Token` si no está definido y construye `ConnectionStrings__ClienteConnection` con la contraseña SA. La cadena usa `Server=127.0.0.1,${MSSQL_HOST_PORT:-1433}`; con `127.0.0.1` se evita el intento previo a `::1` de `localhost`.
- El token también es obligatorio para `dotnet ef`: `Program.cs:15-20` valida antes de `builder.Build()`.
- `TrustServerCertificate=True` es necesario por el certificado autofirmado del contenedor.
- Con SDK 10, `dotnet tool install dotnet-ef --version 6.0.36` falla con `DotnetToolSettings.xml no encontrado`; de ahí el `global.json` temporal con SDK 6.

## 6. Arranque de la API

```bash
cd /datos/desarrollo/demos/NET/BaezStone.Fullstack.Api
source scripts/linux/dev-env.sh

cd BaezStone.Fullstack.Api
dotnet run --no-launch-profile
```

- El script deja `ASPNETCORE_ENVIRONMENT=Development` y `ASPNETCORE_URLS=http://localhost:5082`; se pueden sobreescribir exportándolas antes de `source`.
- `--no-launch-profile` evita el perfil HTTPS (`https://localhost:7276`) cuyo certificado Linux no confía.
- Sin puerto HTTPS, `UseHttpsRedirection` solo emite un warning y sirve HTTP.
- Swagger: `http://localhost:5082/swagger`.

## 7. Verificación (2026-12-11)

| Comprobación | Resultado |
|---|---|
| `docker compose ps` | `Up (healthy)` |
| `sys.databases` | `ClienteDB` presente |
| `__EFMigrationsHistory` | 10 migraciones |
| `GET /swagger/index.html` | 200 |
| `POST /api/usuarios/register` | 201 + `{ userName, token }` |
| `POST /api/usuarios/login` | 200 + token |
| `GET /api/usuarios/1` sin token | 401 |
| `GET /api/usuarios/1` con token | 200 |
| `GET /api/movie` | 200 |
| `OPTIONS /api/clientes` (CORS) | 204 |
| `GET /api/clientes` sin token | **200** (ver deuda) |
| `GET /api/clientes` con token | 200 |

## 8. Deuda y notas

- **`/api/clientes` es público**: `ClientesController.cs:10` tiene `//[Authorize]` comentado desde `8f9b947` (integración Angular). Descomentarlo restaura el 401 que describe `AGENTS.md`, pero rompe el frontend si aún no envía token.
- **Token rotativo**: cada arranque genera un token nuevo; los JWT emitidos antes dejan de validar. Aceptable en desarrollo.
- **Persistencia**: los datos viven en `/datos/mssql-data`; `docker compose down` no borra el directorio.
- **Pin de versión**: `2022-latest` puede cambiar de CU; fijar una etiqueta concreta si se necesita reproducibilidad.
- **Net6 fuera de soporte**: `dotnet build` muestra `NETSDK1138`; es línea base, no una regresión.
- **Puerto 1433**: si se levanta otro SQL Server local, definir `MSSQL_HOST_PORT=1434` en `.env`; `compose.yaml` y `dev-env.sh` lo toman automáticamente.

## 9. Operación y limpieza

```bash
docker compose ps                 # estado
docker compose stop               # detener conservando datos
docker compose start              # reanudar
docker compose logs -f sqlserver  # logs
docker compose down               # eliminar contenedor (datos intactos)
docker compose down -v            # eliminar contenedor y volumen (si se migró a volumen)
```
