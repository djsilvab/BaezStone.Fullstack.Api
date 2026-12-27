# Colección de Bruno — BaezStone.Fullstack.Api

Pruebas manuales de la API desde Bruno.

## Uso
1. Levanta la base (`docker compose up -d`) y la API (F5 en VS Code, `https://localhost:7276`).
2. En Bruno: Open Collection y elige esta carpeta (`docs/bruno`).
3. Selecciona el entorno `local`.
4. En Environments > local > Secrets crea `userName` y `password` con un usuario de prueba propio. Los secretos no se guardan en este repositorio.
5. Ejecuta primero `Usuarios > Login`. El token queda en memoria (`bru.setVar`) y se aplica a todas las peticiones con Auth en Inherit.

## Reglas
- No escribas contraseñas ni tokens en peticiones ni en el entorno; usa variables.
- No uses *Initialize Git* en Bruno: el repositorio ya existe.
