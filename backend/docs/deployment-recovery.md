# P-21 — Validación de despliegue y recuperación

## Objetivo

Verificar que Eunora pueda desplegarse, operar y recuperarse de fallos sin comprometer la integridad de los datos, la seguridad de las credenciales ni la privacidad de los usuarios.

La validación se divide en pruebas locales automatizadas, ensayos sobre staging y pruebas integrales con el cliente móvil.

## 1. TLS y proxy

Se requiere verificar:

- Certificado HTTPS válido y verificable.
- Redirección de HTTP a HTTPS.
- Encabezados reenviados únicamente por proxies confiables.
- Ausencia de acceso público directo a Uvicorn y PostgreSQL.
- Endpoint `/metrics` inaccesible desde Internet.
- Conexión PostgreSQL con `sslmode=verify-full`, verificando el certificado y el nombre del servidor.

La configuración local de desarrollo no constituye evidencia suficiente de estas garantías.

## 2. Respaldo y restauración

El respaldo debe generarse mediante herramientas compatibles con PostgreSQL 16.

Se realizará una restauración en una base independiente y se comprobarán el esquema, la revisión Alembic y la integridad de datos representativos.

Los procedimientos de producción deberán contemplar almacenamiento cifrado, acceso restringido, respaldo externo, restauración en infraestructura separada y registro de los tiempos de recuperación.

No deben restaurarse respaldos sobre la base activa durante las pruebas.

## 3. Retención y eliminación

Situación actual:

- **Perfil:** existe eliminación mediante `DELETE /api/v1/profiles/me`, incluyendo datos relacionados.
- **Consentimientos y métricas del perfil:** no existe una política general de eliminación automática por antigüedad.
- **Rate limiting:** dispone de limpieza oportunista para contadores antiguos, aproximadamente después de 48 horas, sujeta a la ejecución del mecanismo.
- **Prometheus:** retención inicial de 15 días, configurada en P-19.
- **Respaldos PostgreSQL:** plazo de conservación y procedimiento seguro de eliminación pendientes de definición.

La política definitiva deberá aprobarse considerando requisitos funcionales, privacidad, normativa aplicable y operación institucional.

Se requiere una estrategia para evitar la reintroducción indebida de datos eliminados cuando se recuperen respaldos antiguos.

## 4. Pruebas de carga

Se ejecutarán pruebas limitadas contra los endpoints de salud y disponibilidad en desarrollo.

Se registrarán volumen de solicitudes, concurrencia, códigos HTTP, errores de conexión, latencia media y percentil 95.

Posteriormente deberán probarse operaciones autenticadas, transacciones concurrentes y comportamiento del sistema con cargas representativas del MVP.

Los umbrales definitivos de aceptación deberán establecerse mediante requisitos de rendimiento y mediciones en staging.

## 5. Límites de entrada

Se verificarán las validaciones de Pydantic, los límites de paginación y el funcionamiento del rate limiting.

El proxy de producción deberá imponer límites al tamaño del cuerpo HTTP y otras restricciones de tráfico pertinentes.

Los límites se deberán comprobar con solicitudes legítimas, excesivas y malformadas, sin publicar datos personales ni credenciales.

## 6. Cortes de red y reintentos móviles

Se requieren pruebas en Flutter/Android para los siguientes escenarios:

| Escenario | Resultado esperado |
|---|---|
| Pérdida de red antes de enviar una operación | No se crean datos ni se pierde el estado local |
| Pérdida de respuesta tras crear una métrica | Reintento idempotente sin duplicar datos |
| Reintento de una respuesta a intervención | No se duplican eventos |
| Interrupción durante creación de sesión | No se pierde definitivamente el perfil |
| Interrupción durante rotación de credencial | El usuario conserva una vía válida de autenticación |
| Reconexión después de un cierre de aplicación | Se recupera el estado consistente y autorizado |

Las pruebas requieren cliente móvil funcional y deben ejecutarse en un entorno controlado.

## 7. Estado del protocolo de credenciales

La creación de sesiones anónimas utiliza un token generado previamente por el cliente mediante `client_session_token`.

El backend almacena únicamente el hash de la credencial y permite repetir la creación con el mismo token y la misma versión del aviso, devolviendo el perfil existente sin duplicarlo.

La rotación recibe `new_session_token`, también generado por el cliente. La revocación del token anterior y la inserción del nuevo se realizan dentro de una misma transacción.

Para gestionar respuestas perdidas, Flutter deberá almacenar de forma segura el token nuevo antes de enviar la solicitud y conservar temporalmente el anterior hasta comprobar el resultado.

Una rotación exitosa invalida el token anterior. Si la respuesta se pierde, el cliente podrá intentar autenticar con el nuevo token previamente almacenado.

Si la transacción no se confirmó, el token anterior deberá conservar su validez.

El backend incorpora el mecanismo necesario, pero faltan pruebas reales de interrupciones, reconexión y persistencia segura en Flutter/Android.

La pérdida completa de las credenciales continúa sin un mecanismo de recuperación de cuenta.

P-21 permanece parcialmente validada hasta completar las pruebas móviles y operativas correspondientes.

## 8. Evidencias de aceptación

| Área | Estado | Evidencia |
|---|---|---|
| Carga local | Validada localmente | `scripts/load_smoke.py`; ejecución local reportada |
| Restauración local | Validada localmente | `scripts/restore_smoke.sh`; restauración aislada reportada |
| Eliminación y sesiones | Validada localmente | Suite PostgreSQL ejecutada |
| TLS real y proxy | Pendiente | Requiere staging |
| Restauración ante desastre | Pendiente | Requiere entorno independiente |
| Retención de respaldos | Pendiente | Requiere política aprobada |
| Cortes de red en Flutter | Pendiente | Requiere integración móvil |
| Recuperación de credenciales | Parcial | Protocolo implementado en backend; pendiente validación de almacenamiento seguro y recuperación en Flutter/Android |

### Alcance de las evidencias

Las pruebas locales fueron comunicadas como aprobadas durante la
validación de P-21. Los resultados exactos de latencia, los logs
de restauración y la configuración de staging no están incorporados
en este documento.

La aprobación local no acredita los requisitos de producción.

## Conclusión

P-21 solo podrá considerarse plenamente validada cuando los controles bloqueantes se hayan resuelto y existan evidencias de las pruebas realizadas.

La aprobación de pruebas locales no constituye por sí sola autorización para desplegar Eunora en producción.