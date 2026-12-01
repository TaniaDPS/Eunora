# Control contra abuso y cuotas — P-15 (A-03)

## 1. Objetivo

Establecer mecanismos de protección contra el uso excesivo o automatizado de las operaciones sensibles del backend de Eunora, especialmente la creación de sesiones anónimas, la rotación de credenciales y las operaciones de escritura.

La solución incorpora límites de solicitudes (*rate limiting*) y cuotas operacionales, con el propósito de reducir el riesgo de abuso, consumo innecesario de recursos y degradación del servicio.

## 2. Arquitectura del control

El mecanismo utiliza PostgreSQL como almacenamiento compartido de contadores, permitiendo que múltiples workers de FastAPI consulten y actualicen los mismos límites.

Los contadores se almacenan en la tabla `rate_limit_buckets`, incorporada mediante la migración Alembic `20261024_0006`.

Cada contador identifica una operación y un sujeto mediante un digest HMAC-SHA256. Para las solicitudes anónimas se utiliza la dirección IP reconocida por el servidor, mientras que las operaciones autenticadas se limitan por perfil.

Los incrementos utilizan una operación atómica `INSERT ... ON CONFLICT DO UPDATE`, con una condición que impide incrementar el contador cuando se alcanza el máximo permitido.

Los contadores se actualizan mediante transacciones independientes de las operaciones de negocio, de modo que un error posterior no elimina el intento contabilizado.

La fuente de tiempo para el cálculo de las ventanas es PostgreSQL.

## 3. Cuotas iniciales

Se establecen los siguientes límites operacionales preliminares:

| Operación | Límite | Identificación |
| --- | --- | --- |
| Creación de sesión anónima | 5 solicitudes por hora | IP |
| Creación de sesión anónima | 20 solicitudes por día | IP |
| Rotación de credenciales | 10 solicitudes por hora | Perfil |
| Registro de métricas | 240 solicitudes por hora | Perfil |
| Registro de consentimientos | 30 solicitudes por hora | Perfil |
| Respuestas a intervenciones | 60 solicitudes por hora | Perfil |
| Registro de feedback | 30 solicitudes por hora | Perfil |
| Inicio de sesiones de enfoque | 60 solicitudes por hora | Perfil |

Estos valores constituyen parámetros iniciales de protección y no representan límites derivados de mediciones reales de uso.

Deberán revisarse posteriormente en función del comportamiento de los usuarios, las necesidades funcionales de la aplicación y la capacidad disponible de infraestructura.

## 4. Comportamiento ante exceso de solicitudes

Cuando una solicitud supera la cuota configurada, la API devuelve el código HTTP `429 Too Many Requests`.

La respuesta utiliza el formato de errores del backend:

```json
{
  "error": {
    "code": "rate_limit_exceeded",
    "message": "Too many requests; retry later"
  }
}
```

Además, incorpora el encabezado `Retry-After`, que indica el número de segundos restantes para el término de la ventana vigente.

El rechazo ocurre antes de ejecutar la operación protegida.

Los intentos consumen cuota incluso cuando una validación de negocio posterior rechaza la solicitud. Por esta razón, los reintentos idempotentes también pueden recibir HTTP 429.

## 5. Manejo de fallos

Cuando el almacenamiento compartido de contadores no está disponible o se produce un error que impide comprobar los límites, las operaciones protegidas se rechazan con HTTP `503 Service Unavailable`.

El cuerpo de respuesta utiliza el código:

`rate_limit_unavailable`

Este comportamiento evita continuar con operaciones sensibles cuando no es posible verificar sus cuotas.

La protección no debe depender exclusivamente de contadores en memoria, ya que estos no proporcionan una visión compartida entre procesos o instancias independientes de la aplicación.

## 6. Compatibilidad con múltiples workers

El mecanismo de limitación utiliza operaciones atómicas ejecutadas directamente en PostgreSQL.

Cuando dos solicitudes intentan modificar simultáneamente el mismo contador, PostgreSQL coordina la actualización de la fila correspondiente.

Esto permite aplicar cuotas compartidas entre workers conectados a la misma base de datos.

La garantía no se extiende automáticamente a instalaciones que utilizan bases de datos independientes o sistemas de contadores que no comparten el mismo almacenamiento.

## 7. Seguridad y privacidad

Las direcciones IP y los identificadores utilizados para las cuotas se transforman mediante HMAC-SHA256 antes de almacenarse.

El secreto utilizado se configura mediante la variable `RATE_LIMIT_SECRET` y no debe incluirse en el repositorio.

La dirección IP utilizada por el control debe provenir de una fuente confiable.

Cuando exista un proxy inverso, debe configurarse correctamente para evitar que clientes externos manipulen encabezados como `X-Forwarded-For`.

El mecanismo de limitación por IP presenta restricciones conocidas: varios usuarios pueden compartir una dirección debido a NAT y un atacante distribuido puede utilizar múltiples direcciones.

Por lo tanto, el rate limiting no sustituye los controles de infraestructura, las medidas de seguridad de red ni la supervisión operacional.

## 8. Activación por entorno

Durante el desarrollo local cerrado, la protección puede mantenerse deshabilitada mediante:

`RATE_LIMIT_ENABLED=false`

También puede habilitarse localmente para realizar pruebas.

En producción, el mecanismo de rate limiting se activa obligatoriamente, independientemente del valor de `RATE_LIMIT_ENABLED`.

El entorno productivo requiere un secreto seguro y configurado explícitamente.

Esta distinción permite mantener un desarrollo local controlado sin omitir las medidas necesarias antes de publicar el servicio.

## 9. Limpieza de contadores

Los registros antiguos se eliminan mediante una limpieza oportunista, ejecutada aproximadamente una vez por hora por worker cuando recibe solicitudes protegidas.

La política contempla eliminar registros cuyas ventanas tengan más de 48 horas de antigüedad.

Como esta limpieza depende de la ejecución de solicitudes, pueden permanecer registros antiguos durante períodos de inactividad.

Para un despliegue productivo se recomienda complementar este mecanismo con una tarea periódica de mantenimiento.

## 10. Validación y pruebas

Las pruebas de integración se encuentran en:

`tests/integration/test_rate_limits.py`

Los escenarios definidos contemplan:

- Verificar que la creación excesiva de sesiones anónimas genere HTTP 429.
- Comprobar que modificar arbitrariamente `X-Forwarded-For` no permita eludir el límite por IP.
- Validar que la rotación excesiva de credenciales no invalide la última sesión vigente.
- Comprobar que dos solicitudes concurrentes no puedan superar una cuota compartida.
- Verificar que el contador se actualice mediante PostgreSQL y no mediante estado local de un worker.

Adicionalmente, `tests/test_openapi_responses.py` comprueba que las operaciones protegidas documenten los códigos HTTP 429 y 503 y el encabezado `Retry-After`.

La implementación debe considerarse validada una vez superadas las pruebas específicas, las pruebas de regresión, la suite completa y las comprobaciones de calidad del código.

## 11. Consideraciones para el despliegue

Antes de publicar la API de Eunora en Internet, se deberán considerar las siguientes medidas complementarias:

- Utilizar HTTPS mediante un proxy inverso confiable.
- Configurar adecuadamente el tratamiento de encabezados de origen.
- Evitar la exposición directa e innecesaria del puerto de Uvicorn.
- Aplicar límites de tamaño de solicitud, conexiones y tiempos de espera.
- Supervisar respuestas HTTP 429 y 503.
- Ajustar las cuotas según el tráfico legítimo observado.
- Mantener mecanismos de respaldo y recuperación de PostgreSQL.

El control de abuso implementado a nivel de aplicación constituye una medida de protección adicional y no reemplaza la seguridad requerida en la infraestructura de publicación.

## 12. Alcance y limitaciones

El mecanismo propuesto proporciona protección frente a solicitudes repetitivas sobre las operaciones seleccionadas y permite compartir cuotas entre múltiples workers.

No garantiza protección absoluta frente a ataques distribuidos, agotamiento de conexiones anterior al procesamiento de solicitudes, fallos generales de infraestructura ni operaciones que no hayan sido incorporadas explícitamente al control.

La eficacia de los límites por IP depende de la configuración correcta del entorno de red y del proxy de entrada.

Estas limitaciones deberán considerarse durante la preparación del despliegue productivo y la revisión final de seguridad del backend.

## Agenda BE-S25

Scope `agenda-write`: 240 solicitudes por perfil y ventana de 3600 segundos, compartidas por POST/PATCH/DELETE de `/api/v1/agenda/items`. Usa los contadores PostgreSQL existentes entre workers. Responde 429 con Retry-After y falla con 503 si no puede comprobar cuota. Replay consume cuota como las demás escrituras. No se limita por cuerpo ni texto personal.

BE-S26 comparte `agenda-write` con POST `/api/v1/agenda/replanning/apply`. GET
`/api/v1/agenda/conflicts` y POST `/api/v1/agenda/replanning/preview` comparten
`agenda-plan`: 120 solicitudes por perfil/3600 segundos. Los contadores operativos
son independientes de la transacción funcional, también cuando preview no escribe
agenda o una aplicación es rechazada por obsolescencia. Conserva 429/503 uniformes.
