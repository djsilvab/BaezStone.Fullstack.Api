# BaezStone.Fullstack — Guía para agentes

Dos apps independientes, un solo repo. Lee la sección de la app que vas a tocar.

| App | Ruta | Stack | ¿En `BaezStone.Fullstack.slnx`? |
|---|---|---|---|
| API | `BaezStone.Fullstack.Api/` | .NET 6 Web API, EF Core 6.0.36, AutoMapper 12 (+ `Extensions.Microsoft.DependencyInjection` 12), `JwtBearer` 6.0.36, Swashbuckle 6.5.0 (+ `Filters` 8.0.3) | **Sí** (único proyecto) |
| Frontend (existente) | `BaezStone.Fullstack.WebUI/AppWebWithAng11/` | Angular 11.2.19, TypeScript 4.1.6, Angular Material 11.2.13, TSLint, pnpm | No |
| Frontend (base nueva) | `BaezStone.Fullstack.WebUI/AppWebWithAng13/` | Angular 13.1.x, CLI 13.1.1, TypeScript 4.5.2, SCSS, sin linter, pnpm | No |

- El árbol `BaezStone.Fullstack.WebUI/` **sí está versionado en git** (53 archivos en `AppWebWithAng11` desde `44055e4`/`145a1aa`; 31 en `AppWebWithAng13` desde `c1a412e`). Los artefactos de build (`node_modules/`, `dist/`, `out-tsc/`) están ignorados; no asumas que hay carpetas sin versionar.
- `.github/workflows/` está **vacío**: no hay CI ni puertas de calidad en PR. Toda la verificación es local.
- No existe proyecto de tests para la API (ni xUnit ni NUnit). No inventes uno por tu cuenta.

## API — `BaezStone.Fullstack.Api/`

### Estructura y convenciones
- `Models/` (entidades EF) → `Dtos/` (DTOs separados de creación `*CreateDto` / lectura `*ReadDto`) → `Profiles/MappingProfile.cs` (AutoMapper) → `Controllers/`. Existe además `Repositorio/` (interfaz + implementación), usado por las features `Cliente` y `Usuario` (ver abajo).
- AutoMapper se registra una sola vez en `Program.cs` con `AddAutoMapper(typeof(Program).Assembly)`; **todos los mapas nuevos van en `Profiles/MappingProfile.cs`**.
- Las lecturas usan `AsNoTracking().ProjectTo<T>(_mapper.ConfigurationProvider)`. `Movie`/`Category` mapean entidad→DTO de lectura a mano tras `SaveChangesAsync`; `ClienteRepositorio` usa `_mapper.Map<ClienteReadDto>`.
- `MovieReadDto.CategoryNombre` **no** se mapea explícitamente — la convención de aplanado (flattening) de AutoMapper lo obtiene de `Movie.Category.Nombre`. Un campo aplanado nuevo en el DTO debe provenir de una propiedad de navegación, no de un escalar en `Movie`.
- `Movie.Category` es `[JsonIgnore]` + `[ValidateNever]`; se carga a mano después del guardado (`Controllers/MovieController.cs:55`).
- `Category.Estado` existe en la entidad pero **no** está en `CategoryCreateDto`/`CategoryReadDto` — la API nunca lo expone.
- Las rutas son `api/[controller]` → `api/category`, `api/movie`, `api/clientes`. `Category` y `Movie` tienen **solo GET/POST**; `api/clientes` tiene **GET (lista/por id), POST, PUT y DELETE**.
- `Middleware/ErrorHandlingMiddleware.cs` se registra primero y convierte cualquier excepción no controlada en un 500 con `ResponseDto` (`IsSuccess=false`, mensaje en español y el stack solo en Development dentro de `ErrorMessages`). Si `Response.HasStarted` relanza la excepción; los `OperationCanceledException` con `RequestAborted` cancelado se ignoran. No añadas try/catch a nivel de controlador.
- La validación automática de `[ApiController]` también responde `ResponseDto` mediante `InvalidModelStateResponseFactory` (`Program.cs:78-93`). Todo el contrato de error (400/401/404/409/500) usa `ResponseDto`; ya no se usa `ProblemDetails`.
- Hay autenticación JWT registrada (ver feature `Usuario`): `AddAuthentication(...).AddJwtBearer(...)` con `TokenValidationParameters` que validan firma, emisor, audiencia y vigencia (`Program.cs:31-48`); la clave se valida antes de `builder.Build()` (`Program.cs:15-20`); el pipeline es `UseCors` → `UseAuthentication` → `UseAuthorization` (`Program.cs:111-117`). `ClientesController` lleva `[Authorize]`; `UsuariosController` no lleva `[Authorize]` global: login/registro son anónimos y solo `GET {id}` está protegido.
- **CORS**: política nombrada `"Angular"` (`Program.cs:69-73`) con `WithOrigins("https://localhost:4200", "http://localhost:4200")` + `AllowAnyMethod()`/`AllowAnyHeader()`; `app.UseCors("Angular")` va **antes** de `UseAuthentication` (`Program.cs:113`) para que el 401 también lleve cabeceras CORS. Verificado: preflight `OPTIONS` → 204 con `Access-Control-Allow-Headers: authorization`; `Origin` no permitido → sin `Access-Control-Allow-Origin`. Si Ang11 y Ang13 deben correr a la vez, hay que añadir el segundo puerto.
- **Swagger con candado**: `Swashbuckle.AspNetCore.Filters` 8.0.3 y `SecurityRequirementsOperationFilter` esperan el esquema llamado `"oauth2"`; definido como `Type = Http`, `Scheme = "bearer"`, `BearerFormat = "JWT"` (`Program.cs:50-67`), el token se pega **sin** el prefijo `Bearer`. `SwaggerDoc("v1", Title = "BaezStone.Fullstack.Api")`.
- `app.UseHttpsRedirection()` está activo; `dotnet run` usa el perfil de `Properties/launchSettings.json` → `https://localhost:7276` / `http://localhost:5082`, Swagger en `/swagger`.

### Feature `Cliente`
- `Models/Cliente.cs` (Id, Nombres, Apellidos, Direccion, Telefono; `[Key]`, `[Required, MaxLength(100/100/200/20)]`, `= default!`) más `FechaCreacion` (no null, default de BD `SYSUTCDATETIME()`) y `FechaActualizacion` (nullable); registrado como `DbSet<Cliente> Clientes` en `Data/ApplicationDbContext.cs:15`.
- `Dtos/ClienteCreateDto.cs` **incluye `Id`** (decisión: un solo DTO para crear/actualizar) con `[Required, MaxLength]`; `POST` exige `Id == 0` y `PUT` exige `{id:int}` > 0 e igual al `Id` del body. `Dtos/ClienteReadDto.cs` expone `NombreCompleto` (concatenado en `Profiles/MappingProfile.cs`) y **no** expone las fechas.
- `Dtos/ResponseDto.cs` es el sobre único de respuesta (`IsSuccess`, `Result`, `DisplayMessage`, `ErrorMessages`): lo usan el controlador, la validación automática (`Program.cs:78-93`) y el middleware.
- `Repositorio/IClienteRepositorio.cs` + `Repositorio/ClienteRepositorio.cs`: implementados (lecturas con `AsNoTracking().ProjectTo<>`, CRUD, fechas UTC) y registrados con `AddScoped<IClienteRepositorio, ClienteRepositorio>` (`Program.cs:28`). `CreateUpdateCliente` mezcla alta y edición: `Id == 0` crea; si no, actualiza y devuelve `null` cuando no existe.
- `Controllers/ClientesController.cs` → ruta `api/clientes`. GET (lista/por id), POST, PUT y DELETE con `{id:int}`, `ProducesResponseType`, `ResponseDto`, `IClienteRepositorio`, `[Authorize]` a nivel de controlador (`ClientesController.cs:10`) y sin `try/catch`. Deuda: sin `CancellationToken`, `CreateUpdateCliente` mezcla create/update, `GetClientes` sin paginación y `ResponseDto` sin `traceId`.
- **Fechas en UTC** (decisión): el repositorio asigna `DateTime.UtcNow` y el default es `SYSUTCDATETIME()`. La conversión a hora local se hace al presentar (`AT TIME ZONE` en SQL o en el frontend); no usar `DateTime.Now`/`GETDATE()`. Esta máquina está en `SA Pacific Standard Time` (UTC-5): `06:05` en BD = `01:05` local.
- Migraciones de `Cliente`: `20261101053603_AgregarCliente` (tabla `Clientes`), `20261105060429_UpdCliente-FechaCreacionAct` (añade `FechaActualizacion`), `20261105065326_ClienteFechaCreacionDefault` (default `SYSUTCDATETIME()`) y `20261105220604_ClienteMaxLength` (longitudes `nvarchar`).

### Feature `Usuario` (autenticación JWT)
- `Models/Usuario.cs`: `Id`, `UserName` (`[Required, MaxLength(50)]`), `PasswordHash`/`PasswordSalt` (`byte[]`); `[Index(nameof(UserName), IsUnique = true)]`. Registrado como `DbSet<Usuario> Usuarios` en `Data/ApplicationDbContext.cs:16`.
- `Dtos/UsuarioDto.cs` (entrada de Login/Register: `UserName` 4-50 y `Password` 6-50; el setter de `UserName` hace `Trim()`, así la validación evalúa el valor limpio), `Dtos/UsuarioReadDto.cs` (`Id`, `UserName`, nunca hash) y `Dtos/UsuarioTokenReadDto.cs` (`UserName`, `Token`, **sin `Id`**; lo devuelven `Login` y `Register`).
- `Repositorio/UsuarioRepositorio.cs` (`Program.cs:29`): `Existe`/`GetUsuarioById` con `AsNoTracking()` (+`ProjectTo`) y `CancellationToken`; `Register` hashea con HMAC-SHA512 (salt aleatorio), devuelve `null` si el usuario ya existe y, tras `SaveChangesAsync` (para que `usuario.Id` sea el real), mapea a `UsuarioTokenReadDto` y le añade el token (auto-login); la carrera `Existe → Insert` se cubre capturando `DbUpdateException` con `SqlException.Number` 2601/2627 (índice único) y devolviendo `null` → 409; usa `Add` (no `AddAsync`: no hay generadores asíncronos). `Login` devuelve `null` uniforme ante usuario inexistente **o** contraseña mala (anti-enumeración), `VerificarPasswordHash` es privado y usa `CryptographicOperations.FixedTimeEquals`, `CrearToken` firma HS512 con claims `ClaimTypes.NameIdentifier`/`ClaimTypes.Name`, `Expires = UtcNow.AddDays(1)` y `Issuer`/`Audience` desde `AppSettings:*` (`UsuarioRepositorio.cs:102-114`).
- `Controllers/UsuariosController.cs` → `api/usuarios`: `POST Login` (200 con `Result = { userName, token }` / 401 idéntico), `POST Register` (201 + `Location` a `GET {id}` con `Result = { userName, token }` —el `Id` solo viaja en el `Location`, del lado servidor—, 400, 409) y `GET {id:int}` (200, 404). Los tres reciben `CancellationToken`. **Sin `[Authorize]` a nivel de controlador**: login y registro son anónimos; `GET {id}` sí lo lleva (`UsuariosController.cs:71`), aunque no valida propiedad (IDOR: cualquier autenticado lee cualquier id).
- `BaezStone.Fullstack.Api.csproj`: `Microsoft.AspNetCore.Authentication.JwtBearer` **6.0.36** (10.x/8.x incompatibles con net6 → `NU1202`) y `Swashbuckle.AspNetCore.Filters` **8.0.3** (9.x/10.x no soportan net6). La clave JWT **no está en el repo**: `appsettings.json` deja `AppSettings:Token` como placeholder `""` y el valor real vive en User Secrets (`<UserSecretsId>0cca8d94-ae01-441d-893b-34225797d29b</UserSecretsId>` → `%APPDATA%\Microsoft\UserSecrets\<id>\secrets.json`, fuera de git). En Development: `dotnet user-secrets set "AppSettings:Token" "..."`; en otros entornos, `AppSettings__Token`. Clave **rotada** en `e9118ac` (la antigua sigue en el historial de git: comprometida, no reutilizar).
- `Program.cs:31-48`: `ValidateIssuerSigningKey`/`ValidateIssuer`/`ValidateAudience`/`ValidateLifetime` en **`true`**; `ValidIssuer` lee `AppSettings:Issuer` (`BaezStone.Fullstack.Api`) y `ValidAudience` lee `AppSettings:Audience` (`BaezStone.Fullstack.WebUI`) con `?? throw` si faltan; `ClockSkew` sale de `AppSettings:ClockSkewMinutes` (`int.TryParse`, fallback 5 = default del framework); `IssuerSigningKey` reutiliza el `jwtKey` validado al arrancar (no vacío/blanco y ≥64 bytes, `Program.cs:15-20`). Solo Issuer/Audience/ClockSkew siguen evaluándose en la **primera petición autenticada** (la lambda de `AddJwtBearer` no corre en `builder.Build()`).
- Migración: `20261107051358_AgregarUsuario` (tabla `Usuarios` + índice único `IX_Usuarios_UserName`). Evidencia funcional: jwt.io valida la firma con `iss`/`aud` presentes (`Valid JWT`) y `exp − iat = 86400`; `GET /api/clientes` responde 401 sin token y 200 con `Authorization: Bearer`. Auto-login verificado con `curl` (2026-11-13): `Register` → 201 con `{ userName, token }` y `Location .../api/Usuarios/{id}`, `nameid` = id real; duplicado → 409 con `errorMessages`; `UserName` solo espacios → 400; `"  esp…  "` se guarda trimado y el `Login` sin espacios → 200; 401 idéntico para usuario inexistente y password mala; dos registros concurrentes → 201 + 409 (nunca 500). Clave en User Secrets verificada (2026-11-18): arranque con secreto OK; sin secreto y con 64 espacios falla al iniciar (`Program.cs:18`); `ASPNETCORE_ENVIRONMENT=Production` + `AppSettings__Token` arranca; `Register` 201 (`Location /api/Usuarios/7`), `Login` 200, `GET {id}` 401/200 y `GET /api/clientes` 200 con el token nuevo.
- Documentación detallada: `docs/RF-02-usuarios-jwt.md`.

### EF Core y base de datos
- Hay **dos** cadenas de conexión en `appsettings.json`:
  - `DefaultConnection` → LocalDB `PeliculasDB` (`Server=(localdb)\mssqllocaldb;Trusted_Connection=True`).
  - `ClienteConnection` → `Server=localhost;Database=ClienteDB` (SQL Server local, **no** LocalDB).
- `Program.cs:23` registra el `DbContext` con **`ClienteConnection`**, no con `DefaultConnection`; la API actual apunta a `ClienteDB`.
- Las migraciones viven en `BaezStone.Fullstack.Api/Migrations/` (nombres en kebab-case salvo `AgregarCliente`, p. ej. `20260610052233_add-movie.cs`). Hay **10 migraciones**; la más reciente es `20261107051358_AgregarUsuario` y están todas aplicadas en `ClienteDB` y commiteadas.
- **La herramienta global `dotnet-ef` instalada en esta máquina es la v10.0.9 y revienta contra este proyecto net6.0/EF6** (`FileLoadException: Could not load file or assembly 'System.Runtime, Version=8.0.0.0'`). Usa una herramienta 6.x:
  ```bash
  dotnet tool install --global dotnet-ef --version 6.0.36
  ```
- Ejecuta los comandos de EF desde `BaezStone.Fullstack.Api/` (es el proyecto de arranque) o pasa `--project`:
  ```bash
  dotnet ef migrations add <Name>       # desde BaezStone.Fullstack.Api/
  dotnet ef database update             # desde BaezStone.Fullstack.Api/
  ```

### Comandos
```bash
dotnet build BaezStone.Fullstack.Api
dotnet run --project BaezStone.Fullstack.Api
# User Secrets (desde BaezStone.Fullstack.Api/): el secreto no se versiona
dotnet user-secrets set "AppSettings:Token" "$(openssl rand -base64 64)"
dotnet user-secrets list     # imprime el valor en claro: no pegar la salida
```
Sin `AppSettings:Token` (≥64 bytes) la API **no arranca**: en Development sale de User Secrets y en el resto de entornos de `AppSettings__Token`. `dotnet build` siempre muestra `NETSDK1138` (net6.0 está fuera de soporte) — ese warning es la línea base, no una breakage. El SDK por defecto es el 10.0.402; también están instalados los SDK 6.0.428/8.0.421 y el runtime 6.0.36, así que la app arranca.

## Frontend — `BaezStone.Fullstack.WebUI/`

Hay **dos** apps Angular independientes (ninguna está en la solución ni consume la API todavía):

| App | Angular | TypeScript | Extras | Estado |
|---|---|---|---|---|
| `AppWebWithAng11/` | 11.2.19 | 4.1.6 | Material 11.2.13, TSLint | UI de películas con datos mock + scaffolds de `clientes`/`header`/`footer` |
| `AppWebWithAng13/` | 13.1.x | 4.5.2 | SCSS, sin linter | Scaffold con routing vacío |

Ambas fijan Node **14.21.3** con pnpm. Documentación detallada: `docs/RF-03-frontend.md`.

### `AppWebWithAng11/`

### Peculiaridades del toolchain
- **Node 14.21.3 está fijado** tanto en `.npmrc` (`use-node-version=14.21.3`) como en `package.json` (`engines`). La máquina usa nvm4w; no cambies de versión de Node.
- El gestor de paquetes es **pnpm** (`angular.json` → `cli.packageManager: "pnpm"`, `pnpm-lock.yaml`). En el terminal integrado de VS Code `pnpm` funciona directamente (11.22.0).
- **Cuidado con `pnpm` en shells nuevas**: nvm4w dejó en `C:\nvm4w\nodejs\pnpm*` unos shims que apuntan a `global\v11\20c0-19ef0266896`, una instalación de pnpm que ya no existe. En cmd.exe —o en la shell de un agente— el PATH del sistema coloca `C:\nvm4w\nodejs` **antes** que `%PNPM_HOME%\bin`, así que `pnpm` resuelve al shim roto y falla con *"El sistema no puede encontrar la ruta especificada"*. Ya se renombraron a `*.bak` (2026-10-20), pero nvm4w puede recrearlos en el próximo `nvm use`: si reaparecen, usa la ruta absoluta `C:\Users\djsil\AppData\Local\pnpm\bin\pnpm.cmd` (pnpm 11.22.0).
- `pnpm-workspace.yaml` declara `allowBuilds` para `@angular/cli` y `core-js` — esto sustituye al paso manual `pnpm approve-builds` que aparece en `BaezStone.Fullstack.WebUI/notas-angular.txt`. **Lee ese archivo** — es el log de instalación de esta app.
- `node_modules/` ya está instalado. Los componentes nuevos se generan con `pnpm exec ng g c <carpeta>/<nombre> --skip-tests=true` (no se crea archivo spec); los tres de `145a1aa` (`clientes`, `header`, `footer`) sí traen `*.spec.ts`.

### Comandos verificados
```bash
pnpm run build                                              # funciona; genera dist/AppWebWithAng11
pnpm run lint                                               # TSLint (no ESLint) — falla en la línea base, ver abajo
pnpm exec ng test --watch=false --browsers=ChromeHeadless   # usa esto, no `pnpm test` a secas
pnpm exec ng serve                                          # dev server en http://localhost:4200
```
- `pnpm start` es alias de `ng serve`. El primer arranque tarda ~30 s porque no existe caché `.angular/`; después recompila incrementalmente.
- **No ejecutes `pnpm test` a secas** — `karma.conf.js` fija `browsers: ['Chrome']`, `autoWatch: true`, `singleRun: false`, así que abre un Chrome interactivo y se queda vigilando para siempre.
- **Fallos de línea base (preexistentes, no son tu regresión) — no los "arregles" salvo que la tarea sea exactamente eso:**
  - `pnpm lint` → 5 errores: espacio en blanco al final en `src/app/app.component.ts:11`; comillas dobles en `src/app/peliculas/lista-peliculas/lista-peliculas.component.ts:21,27,33`; falta el punto y coma en `:36`.
  - `ng test` → specs del scaffold desactualizadas: `src/app/app.component.spec.ts` espera `title === 'AppWebWithAng11'` y no declara `app-lista-peliculas` (→ `NG0304`). Desde `145a1aa` hay **4 specs** (`app`, `clientes`, `header`, `footer`); los tres nuevos son scaffolds sin lógica y no se han vuelto a ejecutar.

### Convenciones
- SCSS, prefijo de componente `app-`, nombres de archivo en kebab-case, carpeta por funcionalidad.
- `AppModule` declara `AppComponent`, `ListaPeliculasComponent`, `MenuComponent`, `ClientesComponent`, `HeaderComponent` y `FooterComponent`, e importa `BrowserAnimationsModule` y `MaterialModule` (`src/app/material/material.module.ts`, Angular Material 11.2.13 + CDK).
- `app.component.html` renderiza `<app-menu>` y `<app-lista-peliculas [peliculas]="peliculasEpoca80">`; `clientes`/`header`/`footer` están declarados pero **no se usan** en ninguna plantilla ni ruta, y ningún componente está enrutado.
- TSLint exige: **comillas simples**, punto y coma obligatorio, línea de 140 caracteres como máximo, sangría de 2 espacios, sin espacios al final.
- `src/app/app-routing.module.ts` tiene un **array `routes` vacío**; no hay navegación entre componentes.
- `ListaPeliculasComponent` sirve **datos mock hardcodeados** desde un `setTimeout(..., 2500)` — no está conectada a la API.

### Checklist de integración (frontend ↔ API)
El navegador ya puede llamar a la API: la política CORS `"Angular"` cubre `http://localhost:4200` y `https://localhost:4200`. Falta todo lo demás:
1. ✅ **CORS en `Program.cs`** — hecho: preflight 204 y `Access-Control-Allow-Headers: authorization` verificados. Si Ang11 y Ang13 deben correr a la vez, añade el segundo puerto (la política solo cubre `:4200`).
2. `HttpClientModule` importado en `src/app/app.module.ts` — **ausente**.
3. Una URL base en `src/environments/environment.ts` / `environment.prod.ts` (ambos contienen solo `{ production: bool }`).
4. En la API está activo `UseHttpsRedirection()`: llama a la URL **https**, o enruta el dev server a través de un `proxy.conf.json` de Angular y asume que la redirección romperá el proxy — decide esto a propósito.
5. `Environment` todavía no tiene la clave `apiUrl`; añádela en los dos archivos de environment y mantenlos sincronizados mediante la entrada `fileReplacements` de `angular.json`.

### `AppWebWithAng13/`
- Scaffold de Angular **13.1.x** (CLI 13.1.1, TypeScript 4.5.2, RxJS 7.4, Karma 6.3) con SCSS y `AppRoutingModule` (`routes` vacío). **Sin** Angular Material, sin `HttpClientModule`, sin `FormsModule`/`ReactiveFormsModule` y sin linter.
- Mismo toolchain que Ang11: `.npmrc` con `use-node-version=14.21.3`, `"packageManager": "pnpm"` en `angular.json`, `pnpm-lock.yaml` y `pnpm-workspace.yaml` propios. `node_modules/` y `dist/` existen localmente pero están ignorados.
- Comandos: `pnpm start` / `pnpm run build` / `pnpm exec ng test --watch=false --browsers=ChromeHeadless` (no uses `pnpm test` a secas: mismo `karma.conf.js` interactivo).
- **Decisión pendiente**: no está definido si Ang13 reemplaza a Ang11 o conviven. No empieces la integración con la API sin cerrar esa decisión.

## Git
- El árbol `BaezStone.Fullstack.WebUI/` **sí está versionado** (53 archivos en `AppWebWithAng11` + 31 en `AppWebWithAng13`). El `.gitignore` anidado de Angular (`AppWebWithAng11/.gitignore:5,7`) ignora `/dist` y `/out-tsc`, y el `.gitignore` raíz (`:294`) ignora `node_modules/`; los tres quedan fuera de git. La antigua "trampa" de reglas ancladas a la raíz ya no aplica.
- Últimos commits: `e9118ac` (`Protege el token JWT con User Secrets`: clave fuera del repo y validación al arranque) sobre `052a29f` (`Refuerza flujo JWT y documenta Angular`: contrato `{ userName, token }`, trim, 400/401 y docs) y `145a1aa` (componentes Angular 11). Working tree limpio al cierre de `e9118ac`; los cambios de documentación posteriores quedan sin commitear. Rama `feature/next-task`, PR #1 abierto. Confirma con `git status` antes de tocar.
- Documentos de requerimientos/estado: `docs/RF-01-clientes.md`, `docs/RF-02-usuarios-jwt.md`, `docs/RF-03-frontend.md`.
