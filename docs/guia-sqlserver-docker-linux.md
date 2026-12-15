# Guía — Levantar la API en Linux Mint con SQL Server en Docker

| Campo | Valor |
|---|---|
| Tipo | Guía didáctica (conceptos + procedimiento verificado) |
| Alcance | `BaezStone.Fullstack.Api` en Linux Mint con SQL Server 2022 en Docker; API `.NET 6` en el host |
| Estado | Verificado el 2026-12-11: contenedor `healthy`, 10/10 migraciones, Swagger 200, JWT 201/200 |
| Documento operativo | `docs/RF-04-linux-docker.md` (registro de la implementación) |
| Archivos del repo | `compose.yaml`, `.env.example`, `.env` (local, ignorado), `scripts/linux/dev-env.sh`, `docs/guia-sqlserver-docker-linux.md` |

> Esta guía explica **por qué** funciona la Opción A, no solo los comandos. Está pensada como material de estudio: Docker, configuración de .NET, SQL Auth y migraciones de EF Core.

---

## 1. Arquitectura de la solución

SQL Server no tiene paquete nativo para Linux Mint. La solución es ejecutar **solo la base de datos** en Docker y la API en el host:

```
Host Linux Mint                              Contenedor Docker
┌───────────────────────────────┐           ┌────────────────────────────┐
│ API .NET 6 (dotnet run)       │           │ sqlservr                   │
│   conexión → localhost:1433 ──┼─ puerto ─▶│   escucha en :1433         │
│                               │ 1433:1433 │                            │
│ /datos/mssql-data ◀───────────┼─ bind ───▶│ /var/opt/mssql (datos)     │
└───────────────────────────────┘  mount    └────────────────────────────┘
```

Ventajas de esta separación (frente a contenerizar también la API):

- El ciclo de feedback de la API sigue siendo local (`dotnet run`, debugger, hot reload).
- `appsettings.json` no se toca: Windows/LocalDB y User Secrets siguen funcionando igual.
- La API se conecta a `localhost:1433` porque Docker **publica** el puerto del contenedor en el host.
- Los datos viven en `/datos/mssql-data`, fuera del ciclo de vida del contenedor.

---

## 2. Docker: conceptos que intervienen

| Concepto | En esta solución |
|---|---|
| **Imagen** | `mcr.microsoft.com/mssql/server:2022-latest`: plantilla inmutable (Ubuntu + binarios de SQL Server). |
| **Contenedor** | Instancia en ejecución de esa imagen, con su propia capa de escritura. |
| **Puerto publicado** | `1433:1433` publica el puerto en todas las interfaces del host (accesible desde la red); `127.0.0.1:1433:1433` lo limita a la máquina local. Sin publicar, la API (fuera de Docker) no podría conectar. |
| **Bind mount** | `/datos/mssql-data:/var/opt/mssql` monta una carpeta del host dentro del contenedor. |
| **Volumen nombrado** | Alternativa gestionada por Docker. Al inicializarse desde una imagen vacía, **hereda propietario y permisos** del directorio de la imagen. |
| **Healthcheck** | Comando que Docker ejecuta periódicamente dentro del contenedor para decidir si está `healthy`. |
| **Compose** | Herramienta declarativa para describir servicios, redes, volúmenes y políticas de reinicio. |

Diferencia clave para entrevistas: **la imagen no guarda datos**. Todo lo escrito en la capa del contenedor se pierde al recrearlo; por eso la base de datos va a un bind mount o a un volumen.

---

## 3. `compose.yaml` explicado

```yaml
services:
  sqlserver:
    image: mcr.microsoft.com/mssql/server:2022-latest
    container_name: baezstone-sqlserver
    environment:
      ACCEPT_EULA: "Y"
      MSSQL_PID: Developer
      MSSQL_SA_PASSWORD: ${MSSQL_SA_PASSWORD}
      MSSQL_MEMORY_LIMIT_MB: "2048"
    mem_limit: 3g
    ports:
      - "${MSSQL_BIND_ADDR:-127.0.0.1}:${MSSQL_HOST_PORT:-1433}:1433"
    volumes:
      - /datos/mssql-data:/var/opt/mssql
    restart: unless-stopped
    healthcheck:
      test: ["CMD-SHELL", "/opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P \"$$MSSQL_SA_PASSWORD\" -C -Q 'SELECT 1' -b -o /dev/null"]
      interval: 10s
      timeout: 5s
      retries: 12
      start_period: 20s
```

| Clave | Función |
|---|---|
| `ACCEPT_EULA: "Y"` | Obligatorio; sin él el contenedor termina con error. |
| `MSSQL_PID: Developer` | Edición gratuita para desarrollo. |
| `MSSQL_SA_PASSWORD` | Contraseña del usuario `sa`. SQL Server exige ≥8 caracteres y 3 de 4 categorías (mayúsculas, minúsculas, números, símbolos). |
| `MSSQL_MEMORY_LIMIT_MB: "2048"` | El motor de SQL Server reserva memoria de forma agresiva; se acota. |
| `mem_limit: 3g` | Límite del contenedor (cgroup), por encima del límite del motor. |
| `ports` | `IP_host:puerto_host:puerto_contenedor`. Se publica solo en `127.0.0.1` (loopback) porque la API corre en el mismo host; no necesita ser visible desde la red. |
| `volumes` (bind mount) | Persistencia en el host; sobrevive a `docker rm` y `docker compose down`. |
| `restart: unless-stopped` | Reinicia el contenedor si falla o si se reinicia la máquina. |
| `healthcheck` | Ejecuta `sqlcmd ... SELECT 1` dentro del contenedor cada 10 s. |
| `start_period: 20s` | Margen inicial: los fallos durante el arranque no cuentan. |
| `retries: 12` | Tras 12 fallos consecutivos pasa a `unhealthy`. |

### El detalle de `$$`

Compose interpola `${...}` en el YAML usando `.env` **en el host**. Si se escribiera `$MSSQL_SA_PASSWORD`, Compose la sustituiría al generar el contenedor. Con `$$` se envía un `$` literal y la variable se resuelve **dentro** del contenedor, donde sí existe.

### Cómo consultar la salud

```bash
docker compose ps
docker inspect -f '{{.State.Health.Status}}' baezstone-sqlserver
```

Cuando haya varios servicios, esto habilita `depends_on: condition: service_healthy`, que espera a que el servicio esté **listo**, no solo creado.

---

## 4. `.env`: contraseña y secretos

```dotenv
MSSQL_SA_PASSWORD=<contraseña-local-fuerte>
```

- Docker Compose lee automáticamente `.env` del directorio del proyecto y lo usa para interpolar `${MSSQL_SA_PASSWORD}`.
- `.env` está en `.gitignore` (línea 7), así que **no se commitea**; sí se versiona `.env.example` con un placeholder.
- Validación sin exponer el valor:

```bash
docker compose config --quiet          # sintaxis e interpolación
docker compose config --format json    # inspección (no pegar la salida con secretos)
```

- Evitar `$ ; : " '` en la contraseña: rompen la interpolación de Compose o la cadena de conexión.
- En producción se usaría Docker Secrets o un gestor de secretos; para local, `.env` es suficiente.

---

## 5. El primer fallo: permisos del bind mount

Síntoma en los logs (`docker compose logs sqlserver`):

```
SQL Server 2022 will run as non-root by default.
This container is running as user mssql.
/opt/mssql/bin/sqlservr: Error: The system directory [/.system] could not be created.
... Access Denied errno = 0xD(13) Permission denied
```

Causa:

1. Las imágenes recientes de SQL Server 2022 corren como usuario **`mssql` (uid 10001)**, no como root.
2. `/datos/mssql-data` pertenece a `developer` (**uid 1000**) con permisos `drwxrwxr-x`.
3. Para el uid 10001, ese directorio cae en “otros” → solo lectura/ejecución. No puede crear `/.system` (que en realidad es `/var/opt/mssql/.system`).

Soluciones válidas:

| Opción | Comando | Nota |
|---|---|---|
| **ACL (usada)** | `setfacl -m u:10001:rwx -m d:u:10001:rwx /datos/mssql-data` | No requiere `sudo`; el prefijo `d:` aplica el permiso también a archivos nuevos. |
| Cambiar dueño | `sudo chown -R 10001:10001 /datos/mssql-data` | Simple, pero el directorio deja de pertenecer al usuario. |
| Volumen nombrado | `volumes: [mssql-data:/var/opt/mssql]` | Docker copia contenido y permisos de la imagen al crear el volumen vacío. |
| Correr como root | `user: root` | Funciona, pero es mala práctica. |

El **default ACL** (`d:`) es la clave: un ACL normal aplica a los archivos existentes; el default hace que los archivos creados por `sqlservr` hereden el permiso.

---

## 6. Cadena de conexión: de Windows a Linux

Original en `appsettings.json`:

```
Server=localhost;Database=ClienteDB;Trusted_Connection=True;MultipleActiveResultSets=true
```

- `Trusted_Connection=True` es autenticación integrada de Windows (SSPI). **No existe en Linux**, por eso se usa SQL Auth.
- Cadena válida en Linux:

```
Server=localhost,1433;Database=ClienteDB;User Id=sa;Password=<password>;TrustServerCertificate=True;MultipleActiveResultSets=true
```

- `scripts/linux/dev-env.sh` construye la cadena con `Server=127.0.0.1,${MSSQL_HOST_PORT:-1433}`; usar `127.0.0.1` evita el intento previo a `::1` y el consiguiente retardo.
- `TrustServerCertificate=True`: evita validar la cadena de confianza del certificado autofirmado del contenedor.
  - Dato de precisión: este proyecto resuelve `Microsoft.Data.SqlClient` **2.1.7**, donde `Encrypt` no viene activado por defecto. La opción se añadió por robustez y por paridad con versiones modernas (4.x+), donde `Encrypt=true` es el valor por defecto.
- `MultipleActiveResultSets=true` (MARS) se conserva por paridad con Windows.

### Variables de entorno y precedencia

```bash
export ConnectionStrings__ClienteConnection="Server=localhost,1433;..."
```

La convención de .NET es `__` (doble guion bajo) = `:` en la jerarquía de configuración. Es decir, equivale a `ConnectionStrings:ClienteConnection`.

Precedencia del `WebApplicationBuilder` (de menor a mayor):

1. `appsettings.json`
2. `appsettings.{Environment}.json`
3. User Secrets (solo en Development)
4. **Variables de entorno**
5. Argumentos de línea de comandos

Por eso no se editó `appsettings.json`: el mismo binario sigue funcionando en Windows/LocalDB. El proyecto usa `ClienteConnection` (no `DefaultConnection`) en `Program.cs:23`.

---

## 7. Cómo se crean variables de entorno en Linux Mint

Un proceso en Linux recibe del sistema una lista de pares `CLAVE=valor` llamada *entorno*, y todo proceso hijo (shell, `dotnet`, `docker`, VS Code…) hereda una copia.

- `MIVAR=hola` crea una **variable de shell**: solo existe dentro de esa shell.
- `export MIVAR=hola` la convierte en **variable de entorno**: los procesos hijos también la ven.

Consecuencia práctica: `dotnet run` y `dotnet ef` son procesos hijos del shell, así que **sin `export` no reciben la variable**. Además, cada terminal y cada invocación nueva son procesos distintos: un `export` hecho en un comando no sobrevive al siguiente.

| Alcance | Cómo se define | Duración |
|---|---|---|
| Sesión actual | `export VAR=valor` | Hasta cerrar la terminal |
| Un solo comando | `VAR=valor comando` | Solo ese proceso |
| Proyecto | `set -a; source .env; set +a` | La sesión actual |
| Terminales nuevas (usuario) | `~/.bashrc`, `~/.profile`, `~/.config/environment.d/*.conf` | Persistente |
| Todo el sistema | `/etc/environment`, `/etc/profile.d/*.sh` | Persistente |
| Servicio systemd | `Environment=` / `EnvironmentFile=` | Mientras corre el servicio |
| Contenedor Docker | `environment:` / `env_file:` en Compose | Mientras corre el contenedor |

### 7.1 Solo en la sesión actual (lo usado en esta guía)

```bash
export AppSettings__Token="$(openssl rand -base64 64 | tr -d '\n')"
export ConnectionStrings__ClienteConnection="Server=localhost,1433;Database=ClienteDB;User Id=sa;Password=<password>;TrustServerCertificate=True;MultipleActiveResultSets=true"
export ASPNETCORE_ENVIRONMENT=Development
export ASPNETCORE_URLS=http://localhost:5082
```

- Vive mientras esa terminal esté abierta; otro terminal no la ve.
- Se elimina con `unset AppSettings__Token`.

### 7.2 Solo para un comando concreto

```bash
ASPNETCORE_ENVIRONMENT=Development ASPNETCORE_URLS=http://localhost:5082 dotnet run --no-launch-profile
```

La variable existe únicamente durante ese proceso. Útil para pruebas puntuales sin contaminar la sesión.

### 7.3 Desde un archivo `.env` del proyecto

```bash
set -a            # todo lo que se asigne se exporta automáticamente
source .env       # carga MSSQL_SA_PASSWORD
set +a            # desactiva el modo
```

- `.env` está en `.gitignore`; los secretos no entran al repo.
- Es una convención **de la aplicación**, no del sistema: algo tiene que leerlo (tu shell, Compose, `direnv`…).
- En Docker Compose, `.env` se usa para **interpolar** `${MSSQL_SA_PASSWORD}` en el YAML, pero **no** mete todas las variables en el contenedor. Para eso están `environment:` (lo usado aquí) o `env_file:`.

En este repo, el cargador recomendado es `scripts/linux/dev-env.sh`:

```bash
source scripts/linux/dev-env.sh
```

Lee `.env` con un parser propio (no lo ejecuta como shell), genera `AppSettings__Token` si falta, construye `ConnectionStrings__ClienteConnection` y fija `ASPNETCORE_ENVIRONMENT`/`ASPNETCORE_URLS` si no están definidas. Debe **sourcearse**, no ejecutarse: en un subshell los `export` no vuelven al shell padre.

### 7.4 Persistente para tu usuario

| Archivo | Cuándo se lee | Uso típico |
|---|---|---|
| `~/.bashrc` | Bash **interactivo** (terminales) | Variables de desarrollo en terminales nuevas |
| `~/.profile` | Sesión de **login** (incluye el login gráfico de Mint) | Variables que deben ver las apps gráficas |
| `~/.config/environment.d/*.conf` | Sesión de usuario de **systemd** | Formato `CLAVE=valor`, sin `export` |

Ejemplo en `~/.bashrc`:

```bash
export ASPNETCORE_ENVIRONMENT=Development
export ASPNETCORE_URLS=http://localhost:5082
```

Aplicar sin reiniciar: `source ~/.bashrc`.

> **No pongas secretos aquí**: `~/.bashrc` suele ser legible por otros usuarios y queda en texto plano. Para secretos: `.env` con `chmod 600`, User Secrets o un gestor de contraseñas.

### 7.5 Persistente para todo el sistema

| Archivo | Formato | Notas |
|---|---|---|
| `/etc/environment` | `CLAVE=valor` | Sin `export` ni expansión de variables; lo lee PAM para todas las sesiones. |
| `/etc/profile` y `/etc/profile.d/*.sh` | Shell | Solo shells de login. |
| `/etc/bash.bashrc` | Shell | Bash interactivo de todos los usuarios. |

Requieren `sudo` y afectan a todas las cuentas; no es recomendable para una API en desarrollo.

### 7.6 En un servicio systemd

```ini
[Service]
Environment=ASPNETCORE_ENVIRONMENT=Production
EnvironmentFile=/etc/baezstone/api.env
```

`EnvironmentFile` es la forma limpia de dar secretos a un servicio: archivo con permisos `600` y dueño del usuario del servicio.

### 7.7 Alternativa idiomática: User Secrets

El proyecto ya tiene `<UserSecretsId>` en el `.csproj`, así que User Secrets funciona también en Linux (guarda en `~/.microsoft/usersecrets/<id>/secrets.json`):

```bash
cd BaezStone.Fullstack.Api
dotnet user-secrets set "AppSettings:Token" "$(openssl rand -base64 64 | tr -d '\n')"
dotnet user-secrets set "ConnectionStrings:ClienteConnection" "Server=localhost,1433;..."
dotnet user-secrets list
```

Ventaja: archivo fuera del repo y con permisos del usuario. Limitación: **solo se carga con `ASPNETCORE_ENVIRONMENT=Development`**. Las variables de entorno siguen siendo la opción más portable entre entornos.

### 7.8 Cómo comprobar que quedaron definidas

```bash
printenv AppSettings__Token >/dev/null && echo "token definido"
printenv ConnectionStrings__ClienteConnection >/dev/null && echo "cadena definida"
printenv ASPNETCORE_ENVIRONMENT
env | grep -E '^(ASPNETCORE_|DOTNET_|AppSettings__)'
```

`printenv AppSettings__Token` imprime el secreto; mejor redirigir a `/dev/null` o usar `[ -n "$VAR" ] && echo OK`.

### 7.9 Seguridad y errores típicos

| Síntoma / riesgo | Causa o mitigación |
|---|---|
| `AppSettings:Token no está configurado` | Se exportó en otro terminal o faltó `export`. |
| La API sigue usando LocalDB | La variable no está exportada o el nombre no es `ConnectionStrings__ClienteConnection`. |
| Funciona en la terminal pero no en VS Code | VS Code se lanzó antes del `export` o desde el menú gráfico, que no lee `~/.bashrc`. |
| El contenedor no ve la variable | Compose solo interpola; falta `environment:`/`env_file:` en el YAML. |
| `sudo dotnet ...` pierde las variables | `sudo` resetea el entorno; usar `sudo -E` con precaución o un `EnvironmentFile`. |
| Valor con `;` o `$` truncado | Entrecomillar: `export X="a;b"` (en comillas dobles `$` se expande; en simples no). |
| Secreto visible para otros procesos | En Linux, el entorno es legible vía `/proc/<pid>/environ` por el mismo usuario/root; no exportar secretos de larga vida. |

---

## 8. Migraciones de EF Core: qué son y qué hizo `dotnet ef`

Una migración es código C# generado por EF Core (`Migrations/2026..._AgregarUsuario.cs`) con operaciones `Up`/`Down`, más un snapshot del modelo (`*.Designer.cs` y `ApplicationDbContextModelSnapshot.cs`). El proyecto ya tenía **10 migraciones** tipadas; no hay que escribir SQL a mano.

Al ejecutar:

```bash
dotnet ef database update
```

EF Core hace, en orden:

1. **Compila** el proyecto.
2. **Resuelve el host en design-time**: invoca el `Program.Main` real hasta `builder.Build()` para obtener el `DbContext` con la configuración real. Por eso también hay que exportar `AppSettings__Token`: la validación del JWT ocurre **antes** de `builder.Build()` y `dotnet ef` la ejecuta.
3. Compara el modelo actual del `DbContext` con `__EFMigrationsHistory`.
4. Si la base no existe, la crea (`ClienteDB`).
5. Aplica **solo las pendientes**, cada una en su transacción, y registra `MigrationId` + `ProductVersion` (`6.0.36`) en `__EFMigrationsHistory`.

En la salida se ven `CREATE TABLE [Usuarios]`, `CREATE UNIQUE INDEX ...` y el `INSERT INTO [__EFMigrationsHistory]`. Esa tabla de historial es lo que hace el comando **idempotente**: al repetirlo, no aplica nada.

Comprobación independiente de EF:

```bash
docker exec baezstone-sqlserver /opt/mssql-tools18/bin/sqlcmd \
  -S localhost -U sa -P "$MSSQL_SA_PASSWORD" -C -h -1 -W \
  -Q "SET NOCOUNT ON; SELECT name FROM sys.databases; \
      SELECT COUNT(*) FROM ClienteDB.dbo.__EFMigrationsHistory;"
# ClienteDB
# 10
```

`sqlcmd` es el cliente oficial de SQL Server; se ejecuta **dentro** del contenedor, así que no hace falta instalarlo en Linux.

---

## 9. La herramienta `dotnet-ef` y `global.json`

`dotnet ef` no viene con el SDK: es una *global tool* (paquete NuGet). Con el SDK 10 la instalación falló:

```
El archivo de configuración "DotnetToolSettings.xml" no se encontró en el paquete.
```

Los paquetes de herramientas 6.x no son compatibles con el instalador del SDK 10. Solución: instalar bajo el SDK 6 con un `global.json` temporal:

```bash
mkdir -p /tmp/opencode/ef-install && cd /tmp/opencode/ef-install
printf '{\n  "sdk": { "version": "6.0.428" }\n}\n' > global.json
dotnet --version                    # 6.0.428 ← el SDK cambia por el global.json
dotnet tool install --global dotnet-ef --version 6.0.36
export PATH="$PATH:$HOME/.dotnet/tools"
dotnet ef --version                 # 6.0.36
```

Conceptos:

- `global.json` fija la versión de SDK para **ese árbol de directorios**. Al estar en `/tmp`, no afecta al repo ni a su compilación.
- La herramienta se instala en `~/.dotnet/tools`; hay que añadirla al `PATH`.
- La versión `6.0.36` coincide con los paquetes `Microsoft.EntityFrameworkCore.*` del `.csproj`.
- Después, `dotnet ef` desde el proyecto vuelve a usar el SDK 10 para compilar `net6.0`; funciona y solo emite `NETSDK1138` (net6 fuera de soporte), que es línea base.

---

## 10. Por qué la API se sirve por HTTP y no por HTTPS

`Program.cs` tiene `UseHttpsRedirection()` y `launchSettings.json` usa `https://localhost:7276` con un certificado de desarrollo que Linux no confía. Con `--no-launch-profile` y `ASPNETCORE_URLS=http://localhost:5082`:

- No hay puerto HTTPS configurado → el middleware solo emite un warning y sirve HTTP.
- Swagger se habilita porque `ASPNETCORE_ENVIRONMENT=Development`.
- `localhost` no sale de la máquina, así que el certificado no aporta nada en este escenario.

---

## 11. Flujo completo, resumido

```
.env ──interpola──▶ compose.yaml ──▶ contenedor sqlservr (uid 10001)
                                        │
                        bind mount ◀────┘ /datos/mssql-data
                                        │ :1433 publicado
                                        ▼
Program.cs lee ConnectionStrings__ClienteConnection (SQL Auth)
dotnet ef ──▶ crea/actualiza ClienteDB ──▶ __EFMigrationsHistory (10)
dotnet run ──▶ API :5082 ──▶ Swagger / JWT
```

Verificación real obtenida el 2026-12-11:

| Prueba | Resultado |
|---|---|
| `docker compose ps` | `Up (healthy)` |
| `sys.databases` | `ClienteDB` |
| `__EFMigrationsHistory` | 10 |
| `GET /swagger/index.html` | 200 |
| `POST /api/usuarios/register` | 201 + token |
| `POST /api/usuarios/login` | 200 + token |
| `GET /api/usuarios/1` sin/con token | 401 / 200 |
| `GET /api/movie` | 200 |
| `OPTIONS /api/clientes` (CORS) | 204 |
| `GET /api/clientes` sin token | 200 (ver deuda en `RF-04` §8) |

---

## 12. Conceptos para una entrevista

- **Imagen / contenedor / volumen**: la imagen es la plantilla inmutable; el contenedor es una instancia con capa de escritura; el volumen o bind mount es la persistencia fuera del ciclo de vida del contenedor.
- **Publicar vs exponer**: `ports` publica en el host; `expose` solo es visible en la red interna de Docker. Ojo con la interfaz: `1433:1433` abre el puerto a toda la red y `ufw` no lo filtra (Docker inserta sus reglas antes); `127.0.0.1:1433:1433` lo limita a loopback.
- **Bind mount vs volumen nombrado**: el bind depende de una ruta y de sus permisos en el host; el volumen lo gestiona Docker y hereda permisos de la imagen al inicializarse.
- **Configuración en .NET**: jerarquía con `__`, precedencia entorno > User Secrets > appsettings, y por qué los secretos no van al repo.
- **SQL Auth vs Integrated Auth**: `Trusted_Connection` es Windows-only; en Linux, usuario/contraseña y `TrustServerCertificate` si el certificado es autofirmado.
- **Healthchecks**: distinguen “proceso vivo” de “servicio listo”; `start_period` evita falsos negativos durante el arranque.
- **Migraciones EF**: code-first, `Up`/`Down`, tabla `__EFMigrationsHistory`, idempotencia y el detalle de que `dotnet ef` ejecuta `Program.Main` (design-time host).
- **`global.json`**: controla la versión de SDK por directorio; útil con proyectos legacy.
- **No contenerizar por moda**: API en host + base en Docker da mejor ciclo de desarrollo que API + base en Compose.

---

## 13. Chuleta de comandos

```bash
# --- Puesta en marcha ---
cd /datos/desarrollo/demos/NET/BaezStone.Fullstack.Api
cp .env.example .env                 # editar la contraseña SA
mkdir -p /datos/mssql-data
setfacl -m u:10001:rwx -m d:u:10001:rwx /datos/mssql-data
docker compose config --quiet
docker compose up -d
docker compose ps                    # esperar "Up ... (healthy)"

# --- Migraciones ---
source scripts/linux/dev-env.sh
cd BaezStone.Fullstack.Api && dotnet ef database update

# --- API ---
cd /datos/desarrollo/demos/NET/BaezStone.Fullstack.Api
source scripts/linux/dev-env.sh     # define entorno, token y cadena
cd BaezStone.Fullstack.Api && dotnet run --no-launch-profile
# Swagger: http://localhost:5082/swagger

# --- Ciclo de vida ---
docker compose stop                  # detener conservando datos
docker compose start                 # reanudar
docker compose logs -f sqlserver     # logs
docker compose down                  # eliminar contenedor (datos intactos)
docker compose down -v               # eliminar contenedor y volumen (si aplica)
```

---

## 14. Errores frecuentes y causa

| Síntoma | Causa / solución |
|---|---|
| `The system directory [/.system] could not be created` | Permisos del bind mount (uid 10001); aplicar ACL o chown. |
| El contenedor sale tras unos segundos | Falta `ACCEPT_EULA`, contraseña débil o `MSSQL_SA_PASSWORD` no definida. |
| Healthcheck `unhealthy` | `sqlcmd` en otra ruta (`/opt/mssql-tools/bin/`) o contraseña incorrecta en el healthcheck. |
| `AppSettings:Token no está configurado` al arrancar o al usar `dotnet ef` | Falta `AppSettings__Token` (también lo necesita EF en design-time). |
| Error de login `sa` por certificado | Añadir `TrustServerCertificate=True`. |
| `dotnet ef` no instala con SDK 10 | Instalar bajo SDK 6 con `global.json` temporal (sección 9). |
| HTTP 500 al consultar | Ver logs de la API y `docker compose logs sqlserver`; el middleware devuelve `ResponseDto`. |
| `bind: address already in use` al arrancar el contenedor | Otro proceso usa el puerto; verlo con `ss -ltnp \| grep 1433` o definir `MSSQL_HOST_PORT=1434` en `.env`. |
| Conexión lenta la primera vez | `localhost` se resuelve primero a `::1`; usar `127.0.0.1,1433` en la cadena. |
