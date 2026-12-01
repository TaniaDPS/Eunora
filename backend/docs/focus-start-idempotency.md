# P-09 — Inicio de foco idempotente y recuperable

## Contrato

POST /api/v1/focus-sessions exige client_focus_id (UUID).

- 201: nueva sesión creada.
- 200: replay con misma clave y contenido.
- 409: clave reutilizada con otros datos o sesión activa existente.
- 404: intención vinculada inexistente o ajena.
- 422: datos inválidos.

La clave es única por perfil y se conserva durante toda la
vida de la sesión, incluso después de finalizarla.

Un replay devuelve la sesión persistida y su estado actual.
No inicia una segunda sesión ni vuelve a validar una intención
que haya cambiado después de la creación original.

## Sesión activa

Solo puede existir una sesión ACTIVE por perfil.

GET /api/v1/focus-sessions/active devuelve:
- 200: sesión activa del perfil autenticado.
- 404: no existe sesión activa.
- 401: credencial inválida o ausente.

Las sesiones finalizadas permanecen en el historial.

## Concurrencia

El POST adquiere un bloqueo de fila sobre AnonymousProfile
antes de buscar la clave o comprobar la sesión activa.

PostgreSQL también impone restricciones de unicidad sobre:
- (profile_id, client_focus_id).
- profile_id para sesiones con outcome ACTIVE.

## Recuperación móvil

Flutter genera un UUID por operación lógica y conserva la misma
clave al reintentar después de errores de red.

Al reiniciar la aplicación, conserva su credencial anónima
y consulta GET /focus-sessions/active.

P-04 amplía la recuperación con fase, eventos y tiempo efectivo del servidor;
`started_at` por sí solo no distingue trabajo de pausas y descansos.
[Contrato vigente de foco](focus-contract.md).

No se recuperan sesiones si se pierde la identidad anónima.
Una sesión activa no finaliza automáticamente al cerrar Flutter.
