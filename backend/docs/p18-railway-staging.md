# P-18: staging HTTPS en Railway

Estado: configuración y validación en curso; P-18 todavía no está certificado.
No incluye cuentas, cambios visuales, APK de entrega ni activación de Random Forest.

## Origen y despliegue

Proyecto: eunora-staging, entorno staging.
Proyecto Railway: 829a973d-895f-49dd-96f5-82e934d7eaf9.
API disponible: https://api-staging-4365729e.up.railway.app.
HTTPS y /api/v1/health + /api/v1/ready verificados con 200 el 12 de noviembre de 2026.
/metrics sin credencial devuelve 404. PostgreSQL confirma la revisión 20261112_0022.

La fuente es el repositorio bienestar-digital-backend de GitHub. Railway construye
el último stage runtime del Dockerfile; no requiere Docker Hub, publicar imágenes
manualmente ni desplegar compose.yaml. El entorno production inicial queda sin uso.
La rama de validación es codex/p18-railway-staging. El PR siempre apunta a main;
cambiar la fuente a main solamente después de la revisión y merge del usuario.

La configuración nativa del servicio debe contener:

| Ajuste | Valor |
| --- | --- |
| Dockerfile | Dockerfile |
| Pre-deploy | alembic upgrade head |
| Límite del pre-deploy | 300 segundos |
| Healthcheck | /api/v1/ready |
| Espera del healthcheck | 120 segundos |
| Réplicas | Una |
| Reinicio | ON_FAILURE, máximo tres |
| Puerto público de destino | 8000; PORT=8000 en Railway |

El contenedor admite PORT y conserva 8000 por defecto en desarrollo. Usa exec para
entregar señales al servidor y no duplica el log seguro con access logs de Uvicorn
que podrían contener consultas o rutas privadas sin normalizar.

No se incorpora railway.toml: Railway lo deprecó y los servicios nuevos ya no
pueden adoptarlo. Se utilizan las opciones nativas de Railway, sin agregar un SDK
de infraestructura o dependencias Node al backend Python.

## Variables y TLS

APP_ENV=production, APP_DEBUG=false, DB_ECHO=false, RATE_LIMIT_ENABLED=true,
DETECTION_BACKEND=rules y EXPECTED_DB_REVISION=20261112_0022.
PUBLIC_BASE_URL coincide con el origen HTTPS reservado.
POSTGRES_DB, POSTGRES_USER, POSTGRES_PASSWORD y DATABASE_HOST referencian el servicio
Postgres16. Base eunora_staging, usuario eunora_app, puerto 5432.
Contraseña y RATE_LIMIT_SECRET/METRICS_AUTH_TOKEN independientes, generados y
almacenados en Railway; nunca en Git ni en la documentación.

PostgreSQL usa la imagen SSL oficial con tag 16 y volumen privado en
/var/lib/postgresql/data. No se habilita TCP proxy público para la base.
DB_SSLMODE=verify-full conserva verificación del emisor y del hostname privado.
La CA pública del servidor debe obtenerse mediante acceso autenticado; comprobar
que el certificado incluye el hostname privado en sus SAN.

El argumento de build POSTGRES_SSL_CA admite únicamente el PEM público de la CA.
No es una contraseña ni una clave privada. Se instala en el almacén de CA del
contenedor y PGSSLROOTCERT apunta a ese almacén, tanto para Alembic como Uvicorn.
Una rotación de CA requiere reconstruir el servicio. No se permiten disable,
require sin verificación de identidad o excepciones de certificado como solución.

FORWARDED_ALLOW_IPS=100.64.0.0/10,127.0.0.1 es la lista seleccionada expresamente
por el usuario para este staging. Conserva el rechazo a asterisco y redes /0,
incluida ::/0. El CMD activa --proxy-headers y pasa --forwarded-allow-ips con esa
variable; usa la misma lista como fallback si la variable no está definida o está
vacía. En producción Settings sigue exigiendo una variable explícita no vacía.

La lista de una sola IP falló al pasar el peer de 100.64.0.14 a 100.64.0.4 durante
un redespliegue. La red CGNAT permite esa rotación, pero amplía la confianza a
todo ese rango: no identifica por sí sola al proxy ni garantiza exclusividad.
Se conserva el entorno dedicado con servicios de confianza y sin TCP proxy público
para api. Esta es una decisión de configuración de staging, no una garantía de
Railway de que el rango sea estable. Consultar sus
[especificaciones de red pública](https://docs.railway.com/networking/public-networking/specs-and-limits).

Validar después del despliegue, sin seguir redirecciones:

```sh
curl -I -H "X-Forwarded-Proto: https" https://api-staging-4365729e.up.railway.app/api/v1/health/
```

Debe devolver 307 con Location hacia https://.../api/v1/health. Comprobar también
sin esa cabecera y con X-Forwarded-Proto: http, para verificar la normalización
en el ingreso público. Registrar el SHA y resultados en el PR antes de dar por
corregido el bloqueo; un /health=200 por sí solo no es esa evidencia.
Railway termina TLS y redirige GET HTTP a HTTPS. Verificar ambos comportamientos
en el dominio real. No agregar otra capa de proxy/certificados a Uvicorn.

## Observabilidad

Los logs existentes conservan método/ruta normalizada/estado/tiempo/request_id,
sin perfil, credenciales ni cuerpos. Los access logs de Uvicorn quedan desactivados.
El endpoint /metrics continúa oculto sin su Bearer operativo.

Se agregan usage_metric_processing_seconds (base y detección, sin transferencia
de red) y detection_results_total con etiquetas acotadas strategy/outcome.
Los replays no duplican el contador de decisiones; unavailable distingue fallos
controlados de abstenciones. No incluyen perfil, notas, categorías ni IDs cliente.
La evaluación síncrona se ejecuta mediante el threadpool estándar de Starlette;
una inferencia lenta no bloquea las otras solicitudes del event loop.

Estos contadores no se presentan como latencia pura del modelo ni como telemetría
de captura o de la cola local. Sus mediciones móviles pertenecen a los recorridos
Android, sin inventar nuevos envíos de datos del teléfono en esta tarea.

## Cierre operativo pendiente

No certificar P-18 solamente por un healthcheck aprobado. Registrar:

- HTTPS verificable, redirección, readiness con esquema correcto y rechazo de
  credencial inválida; verificar persistencia tras redespliegue.
- Programación diaria de scripts.privacy_maintenance, backups diarios externos,
  expiración máxima 30 días y ledger independiente según P-17.
- Monitor continuo y destino real de alertas. El healthcheck Railway solo controla
  la habilitación inicial de tráfico; no sustituye monitorización continua.
- Mil operaciones autenticadas mixtas con diez clientes, p95 consulta <=3 s,
  fallos 5xx <1%, sin errores de integridad; documentar mezcla y recursos.
- Restauración en base separada, ledger aplicado en cuarentena y credenciales
  restauradas revocadas antes de exponer servicio. RPO <=24 h y RTO <=2 h.
- Rollback a la revisión anterior compatible sin downgrade destructivo del esquema.
  Mantener rules; no certificar evaluación o despliegue de ML con un modelo sintético.

Las pruebas ya aprobadas sobre el mismo SHA no se repiten. Las pruebas locales
se limitan a cambios afectados y el CI completo se inicia una vez mediante el PR.

## Evidencia obtenida y límites

- Imagen runtime construida; usuario sin privilegios, CA accesible y Alembic
  disponible. Arranque probado con PORT=8765 y /health=200.
- 31 pruebas de configuración/readiness y 75 de métricas/telemetría aprobadas;
  Ruff, formato, mypy sobre 109 archivos e inventario OpenAPI aprobados.
- Carga sobre a379743: 1.000 solicitudes, diez clientes concurrentes, 900 respuestas
  200 y 100 respuestas 201, sin fallos de red o HTTP. Media 330,6 ms; p95 486,9 ms.
  Diez tipos de operación: lecturas, PATCH de tarea y alta de métricas con detección.
  Un perfil sintético compartido para observar contención, sin textos privados ni
  consentimiento de entrenamiento. Integridad y borrado del fixture comprobados.
  Esto no mide un historial grande, diez propietarios ni eficacia de ML.
- Restauración lógica real en otra base del mismo PostgreSQL: 24,11 segundos,
  incluyendo operaciones de control. El snapshot contenía un perfil sintético que
  se borró después; un ledger fresco independiente eliminó ese perfil al reconciliar
  el restore y revocó todas las sesiones restauradas. La sesión viva de la base
  original siguió funcionando. Base, dump, ledger temporal y fixtures eliminados.
  Es un ensayo pequeño de cuarentena; no acredita recuperación ante caída regional.
- API y PostgreSQL 16 desplegados en sfo, una réplica cada uno, plan trial. Base
  con volumen persistente y sin dominio público ni TCP proxy.
- Retención diaria autorizada expresamente por el usuario y programada en el servicio
  privacy-retention: `0 6 * * *`, solo staging, sin dominio público, reinicio NEVER.
  Próxima ejecución informada por Railway: 2026-11-13 06:00 UTC; primera ejecución
  programada todavía pendiente de observar. Reutiliza scripts.privacy_maintenance
  y sus plazos de 90/30 días, con referencias a las variables de api. No borra backups.
- Backups diarios y RPO quedan **pendientes por decisión explícita del usuario**.
  La API de Railway rechazó la programación: exige workspace Pro. No se cambió
  el plan, no se contrató almacenamiento ni se prometen backups automáticos.
  El ensayo de pg_dump/restore no sustituye esa programación.
- Correo de la cuenta Railway elegido como destino de alertas. La API rechazó la
  configuración del canal y la consulta de reglas devuelve una lista vacía.
  Configuración y entrega de alertas, así como monitorización continua, pendientes;
  el healthcheck de despliegue no cubre ese requisito. No publicar el destinatario.
- Las pruebas de CI completas del SHA final se dejan al workflow normal del PR,
  sin polling ni reruns manuales. No se certifica todavía el 90% ni ML real.
- El despliegue 023b096 terminó SUCCESS, pero falló la comprobación específica
  de redirección HTTPS. La corrección posterior explicita los flags del proxy y
  la lista CGNAT solicitada; sus resultados de staging se registran en el PR #52.
- Corrección del proxy: 36 pruebas de configuración y salud aprobadas, incluidos
  peers rotados dentro del CIDR y rechazo de cabeceras desde un peer no confiable.
  Ruff y formato afectados aprobados; mypy sin errores en los 109 archivos de app.
  Imagen runtime construida y CMD real probado: PORT=8765, override explícito de
  FORWARDED_ALLOW_IPS y petición HEAD con redirección 307 hacia HTTPS correctos.

## Recuperación y rollback

Ante un despliegue defectuoso, conservar el esquema 20261112_0022 y restaurar la
revisión compatible anterior desde Deployments de Railway. No ejecutar downgrade
destructivo ni cambiar la fuente a otra rama como sustituto del rollback. Mantener
DETECTION_BACKEND=rules; no existe un modelo real aprobado para promover o revertir.
El ensayo de rollback del despliegue sigue pendiente; estas instrucciones no son
evidencia de una recuperación ejecutada.

Ante pérdida de base, mantener el servicio sin tráfico hasta restaurar en una base
separada y aplicar un ledger fresco mediante `scripts.privacy_maintenance
--restore-ledger ... --confirm-quarantined-restore`, revocando sesiones restauradas.
Sin backups periódicos y ledger independiente conservado no se garantiza RPO.
El procedimiento completo permanece en [privacidad y retención](p17-privacidad-retencion.md).

## Actualización de autenticación Google y nombres (0024–0025)

Aplicar exclusivamente al servicio `api` de staging, con autorización del
equipo. No modificar PostgreSQL, sus credenciales, TLS ni el servicio de
retención. No publicar secretos ni tokens.

1. Confirmar que CI del PR está en verde y que la rama a desplegar contiene
   solo las migraciones hasta `20261130_0025`. Comprobar la revisión actual
   de la base con `alembic current` en el entorno correcto (esperada: 0023).
2. Generar un `pg_dump` en formato custom de staging; verificar su integridad
   y restaurarlo en una base aislada. Registrar revisión y recuentos básicos.
   Conservar el respaldo en almacenamiento privado.
3. Coordinar una ventana de mantenimiento y detener cambios de usuarios.
   Evitar un despliegue automático intermedio: suspender temporalmente el
   autodespliegue si está habilitado y preparar el merge aprobado a `main`.
   No desplegar la imagen antigua con la nueva revisión esperada.
4. En Variables del servicio `api`, preparar `GOOGLE_CLIENT_ID` con el ID
   OAuth de tipo aplicación web que utiliza el frontend (no el secreto OAuth)
   y `EXPECTED_DB_REVISION=20261130_0025`. Mantener las demás variables.
   Confirmar el pre-deploy `alembic upgrade head` y healthcheck `/api/v1/ready`.
5. Desplegar el commit aprobado de `main` junto con las variables preparadas
   en una sola operación coordinada. El pre-deploy aplica 0024 y luego 0025;
   no ejecutar SQL manual ni migraciones paralelas. Revisar sus logs. Si falla,
   detener el despliegue y diagnosticar; no forzar la revisión de Alembic.
6. Comprobar `alembic current` = `20261130_0025`, `/api/v1/health` y
   `/api/v1/ready` = HTTP 200. Probar registro, login correo y Google, recuperación
   y edición de nombre, transición anónima y rechazo 403 del PUT anónimo.
   Verificar que los datos anteriores siguen disponibles.
7. Rehabilitar autodespliegue al terminar y distribuir el frontend compatible.
   Si hay un fallo, mantener la ventana de mantenimiento, evaluar una corrección
   hacia delante y conservar el respaldo. No ejecutar downgrade automático: 0024
   impide revertir si existen cuentas Google. Restaurar un respaldo solo con
   autorización explícita y evaluación de datos posteriores al respaldo.

La revisión 0025 agrega una columna nullable; el apodo anónimo permanece local
por contrato de la API. El procedimiento es un plan, no evidencia de despliegue.

Si alguna base de pruebas ya recibió una versión previa de 0025, comprobar que
no existan nombres asociados a perfiles sin cuenta antes de exponerla. Cualquier
limpieza excepcional debe aprobarse y respaldarse; no se modifica 0025 ni se
añade otra migración para el staging que aún parte de 0023.

## Transición al monorepositorio

La configuración anterior describe el despliegue existente. Tras validar el nuevo repositorio, Railway podrá usar `TaniaDPS/Eunora`, raíz `/backend` y el Dockerfile de esa carpeta, conservando la API, el dominio y PostgreSQL. No cambiar el origen antes de validar el head 0025, las pruebas y un respaldo. El servicio de retención requiere la misma revisión de origen. No se ha realizado el cambio de Railway.

### Revisión 0026: verificación y recuperación de contraseña

La revisión `20261203_0026` agrega una columna nullable y una tabla para códigos
sin alterar los datos existentes. Antes del despliegue, comprobar el head real
(no asumir que staging está actualizado), respaldar y probar la restauración.
Actualizar `EXPECTED_DB_REVISION=20261203_0026` al desplegar la nueva revisión.
Configurar `AUTH_DETAILED_ERRORS=false` antes de desplegar el backend: con
`APP_ENV=production` el arranque rechazará el valor `true`. Mantener
`EMAIL_AUTH_ENABLED=false` mientras se coordina la migración y se valida el
APK compatible. Configurar las credenciales de Gmail y `EMAIL_CODE_SECRET`
como variables secretas del servicio, sin activarlas aún; comprobar CI,
readiness, verificación y recuperación en un entorno aislado. Solo habilitar
`EMAIL_AUTH_ENABLED=true` de forma coordinada cuando backend, migración,
frontend y Gmail estén listos. No se modifica Railway desde este cambio.
Para credenciales, límites y activación, consultar
[verificación y recuperación de correo](email-verification.md). No reutilizar
ni modificar `GOOGLE_CLIENT_ID` para enviar mensajes.
