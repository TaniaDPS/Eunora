# P-18 — Configuración segura de producción

Para el staging desplegado en Railway, configuración y evidencia actual:
[P-18 Railway](p18-railway-staging.md). No confundir HTTPS operativo con backups
programados o con la certificación de release.

## Objetivo

Impedir que Eunora se inicie en producción con opciones de depuración, credenciales predeterminadas o parámetros de conexión inseguros.

## Guardas de arranque

Cuando `APP_ENV=production`, la configuración debe cumplir:

| Variable | Requisito |
|---|---|
| `APP_DEBUG` | `false` |
| `DB_ECHO` | `false` |
| `POSTGRES_DB` y `POSTGRES_USER` | Identificadores válidos y no predeterminados |
| `POSTGRES_PASSWORD` | Credencial segura y no predeterminada |
| `RATE_LIMIT_SECRET` | Secreto seguro e independiente |
| `METRICS_AUTH_TOKEN` | Credencial segura e independiente |
| `DATABASE_HOST` | Dirección de PostgreSQL válida y no local |
| `DB_SSLMODE` | `verify-full` |
| `PUBLIC_BASE_URL` | Origen HTTPS válido |
| `FORWARDED_ALLOW_IPS` | IPs o redes específicas del proxy confiable |

Las contraseñas y secretos no deben guardarse en Git.

## TLS de PostgreSQL

En producción se utiliza `sslmode=verify-full`, que exige verificar tanto el certificado del servidor PostgreSQL como la coincidencia de su nombre.

El servidor de base de datos debe disponer de un certificado válido y la aplicación debe contar con la autoridad certificadora correspondiente.

Una configuración válida no garantiza que el servidor esté disponible: la conexión debe comprobarse durante el despliegue mediante las migraciones y `/api/v1/ready`.

## HTTPS y proxy inverso

`PUBLIC_BASE_URL` define el origen público esperado. Su validación exige HTTPS, pero no instala ni configura certificados TLS.

El proxy de producción deberá:

- Terminar correctamente las conexiones HTTPS.
- Redirigir HTTP a HTTPS.
- Transmitir el esquema original mediante `X-Forwarded-Proto`.
- Sobrescribir o sanear los encabezados de cliente antes de reenviarlos.
- Impedir el acceso directo no autorizado al servidor Uvicorn.
- Mantener `/metrics` fuera de la superficie pública.

`FORWARDED_ALLOW_IPS` se utiliza para restringir los proxies cuyos encabezados puede aceptar Uvicorn. La dirección debe corresponder al proxy real, no a una IP de ejemplo.

## Desarrollo

En desarrollo se permite PostgreSQL local sin TLS y las opciones de depuración pueden configurarse explícitamente.

Estas excepciones no deben trasladarse a producción.

## Validación

Se requiere comprobar las guardas de configuración mediante pruebas automatizadas, ejecutar la suite completa y validar el despliegue real mediante HTTPS, certificados, reglas de red y conexiones a PostgreSQL.

**Hallazgo relacionado:** A-13.

**Tarea:** P-18 — Imponer guardas de configuración de producción.
