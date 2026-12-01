# P-19 — Observabilidad operativa de Eunora

## Objetivo

Completar la observabilidad iniciada en BE-S15 mediante un recolector Prometheus, reglas de alerta, retención y comprobaciones operativas de salud.

## Métricas disponibles

El backend publica métricas de solicitudes HTTP, código de respuesta, duración, solicitudes concurrentes e información estática de la aplicación.

Las rutas se registran como plantillas normalizadas. No deben utilizarse como etiquetas identificadores de perfiles, tokens, direcciones IP, parámetros de consulta ni valores personales.

El endpoint `/metrics` requiere la autenticación implementada en P-17.

## Recolección

Prometheus obtiene métricas de la API mediante `http://api:8000/metrics`, con autenticación Bearer.

- Intervalo de scraping: 30 segundos.
- Tiempo máximo por scraping: 10 segundos.
- Evaluación de alertas: cada 30 segundos.
- El propio recolector también publica sus métricas operativas.

Prometheus se ejecuta opcionalmente mediante el perfil `monitoring` de Docker Compose y no publica su puerto HTTP al host.

## Retención

Se establece inicialmente una retención de 15 días y un límite de 1 GB para bloques históricos.

Los archivos temporales, WAL y necesidades de almacenamiento adicionales deben considerarse al dimensionar el volumen.

La retención debe revisarse antes de producción de acuerdo con el volumen real de métricas, la capacidad disponible y la política institucional.

## Alertas definidas

**EunoraMetricsUnavailable:** detecta fallos continuos de scraping de la API.

**EunoraHighServerErrorRate:** detecta una proporción elevada de errores HTTP 5xx cuando existe suficiente volumen de solicitudes.

**EunoraHighLatency:** detecta latencia elevada del percentil 95.

Estos umbrales son iniciales y requieren validación con tráfico representativo.

La evaluación de alertas no equivale al envío de notificaciones. Antes de producción debe definirse el destinatario, canal de aviso y mecanismo de entrega, por ejemplo Alertmanager.

## Salud del recolector

Docker Compose utiliza las verificaciones oficiales de salud y disponibilidad del servidor Prometheus.

Adicionalmente se supervisa la variable `up` para detectar problemas de scraping de Eunora.

Una caída completa de Prometheus no puede notificarse mediante reglas evaluadas únicamente por ese mismo proceso. Antes de producción debe existir una supervisión externa del recolector.

## Separación de imágenes Docker

El Dockerfile dispone de las etapas `development` y `runtime`.

La etapa de desarrollo instala Pytest, Ruff y Mypy y contiene el directorio de pruebas.

La etapa final instala únicamente las dependencias de ejecución necesarias para la API y las migraciones.

La imagen destinada a producción debe construirse explícitamente utilizando `--target runtime`.

## Seguridad y despliegue

- No publicar el puerto de Prometheus en Internet.
- Mantener la credencial del recolector fuera de Git.
- Bloquear `/metrics` en el proxy público.
- Restringir la comunicación entre recolector y API.
- Configurar TLS cuando la red entre componentes no sea confiable.
- Revisar políticas de respaldo y retención de datos operativos.

## Criterios de validación

P-19 requiere validar la configuración de Prometheus mediante `promtool`, comprobar el health check del recolector, confirmar scraping autenticado y ejecutar la suite completa del backend.

La validación de producción requiere comprobar también la red real, persistencia del volumen, alertas, notificaciones y recuperación ante fallos.

**Hallazgos relacionados:** A-14 y A-16.

**Tarea:** P-19 — Completar observabilidad operativa.