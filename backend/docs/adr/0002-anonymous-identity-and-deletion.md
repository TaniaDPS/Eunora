# ADR-0002: Identidad anónima, idempotencia y eliminación

## Estado

Aceptado para el backend actual.

## Decisión

FastAPI genera los UUID de identidad y sesión; el cliente genera los tokens opacos. PostgreSQL conserva únicamente el hash SHA-256 de cada token. El perfil autenticado, no un UUID del cuerpo, delimita cada consulta.

Cada métrica incluye `client_metric_id`. La combinación perfil/UUID es única y guarda una huella SHA-256 del contrato canónico. Un reintento idéntico devuelve la métrica e intervención existentes; contenido diferente genera 409. El mismo UUID puede existir en otro perfil.

Las respuestas a intervenciones usan una clave distinta, `client_response_id`, única por perfil. Su comparación y serialización se describen en [Arquitectura: respuestas y feedback](../architecture.md#respuestas-y-feedback).

La creación de sesiones anónimas es idempotente mediante un token generado previamente por el cliente. Repetir una solicitud con el mismo token y la misma versión de privacidad recupera el perfil existente sin duplicarlo. Al eliminar un perfil se borran sesiones y recursos en cascada; solo queda un recibo no vinculable.

## Ciclo de vida de la sesión

El cliente envía `Authorization: Bearer <session_token>`. No sustituye la identidad mediante un `profile_id` en el cuerpo. `app/api/dependencies.py` solo acepta sesiones cuyo `revoked_at` sea nulo y cuyo perfil todavía exista.

| Operación | Respuesta válida | Efecto |
| --- | --- | --- |
| `POST /api/v1/sessions/anonymous` | 201, perfil y token | Crea perfil, sesión, preferencias predeterminadas y acuse de privacidad vigente. |
| `GET /api/v1/sessions/me` | 200, `ProfileRead` | Lee el perfil de la credencial presentada; no emite otro token. |
| `POST /api/v1/sessions/me/rotate` | 200, `AnonymousSessionRotated` | Revoca esa sesión y crea otra del mismo perfil. |
| `DELETE /api/v1/sessions/me` | 204 sin cuerpo | Revoca solo esa sesión; conserva perfil, datos y otras sesiones existentes. |
| `DELETE /api/v1/profiles/me` | 200, `DeletionResult` | Elimina el grafo del perfil, incluidas todas sus sesiones; emite recibo. |

La creación exige `privacy_notice_acknowledged=true` y una versión que coincida con `PRIVACY_NOTICE_VERSION`. Una versión distinta devuelve 409 antes de generar entidades; un cuerpo inválido devuelve 422. Ese acuse no habilita procesamiento de métricas ni demuestra que el cliente haya presentado el contenido del aviso.

client_session_token es obligatorio y debe cumplir el formato canónico del backend.

### Rotación, atomicidad y fallos

`app/services/sessions.py` revoca mediante un `UPDATE ... WHERE revoked_at IS NULL RETURNING profile_id`. Si otra operación ya revocó o rotó esa sesión, devuelve 401. La revocación condicional y la inserción del hash de la credencial nueva comparten transacción. La generación del token corresponde al cliente.

La rotación devuelve exactamente `profile_id`, `session_token`, `token_type` y `created_at`; esta fecha pertenece a la nueva sesión. No cambia las preferencias, consentimientos o intenciones. No revoca otras sesiones del mismo perfil. La revocación simple también hace rollback si falla el commit. Un Bearer ausente, inválido o revocado recibe 401 con `WWW-Authenticate: Bearer`; repetir DELETE tras un cierre exitoso recibe 401, no otro 204.

Ejemplo PowerShell, después de crear `$apiBase` y `$headers` como indica el [README](../../README.md#primeras-solicitudes):

$newToken = New-SessionToken

$rotationBody = @{
    new_session_token = $newToken
} | ConvertTo-Json

$rotated = Invoke-RestMethod -Method Post `
    -Uri "$apiBase/sessions/me/rotate" `
    -Headers $headers `
    -ContentType 'application/json' `
    -Body $rotationBody

$headers = @{ Authorization = "Bearer $newToken" }

Invoke-RestMethod -Uri "$apiBase/sessions/me" -Headers $headers

# Cierra la sesión nueva; no elimina el perfil.
Invoke-RestMethod -Method Delete -Uri "$apiBase/sessions/me" -Headers $headers
```

El cliente debe generar y almacenar de forma segura la nueva credencial antes de solicitar su rotación. Si la respuesta se pierde, puede comprobar si el nuevo token autentica correctamente. Debe conservar el token anterior hasta resolver el resultado de la operación. La rotación no proporciona por sí misma recuperación entre dispositivos ni permite restaurar credenciales perdidas permanentemente.

### Eliminación y límites

`app/services/privacy.py` elimina el perfil en la misma transacción que crea un recibo en `deletion_receipts`, sin FK al perfil eliminado. La cascada incluye sesiones, intenciones, focos, métricas, intervenciones, eventos de respuesta, feedback, preferencias y consentimientos. Las sesiones de otros perfiles se conservan. Este contrato no acredita eliminación en respaldos ni en el dispositivo; la política de retención y su comunicación al usuario siguen pendientes.

## Evidencia

- HTTP local con SQLite/dobles: `tests/test_session_lifecycle.py::test_rotation_keeps_profile_and_returns_only_a_committed_hashed_token`, `tests/test_session_lifecycle.py::test_rotation_failure_rolls_back_revocation_and_replacement`, `tests/test_session_lifecycle.py::test_cancelled_rotation_rolls_back_before_releasing_the_session`, `tests/test_session_lifecycle.py::test_revocation_only_affects_presented_session_and_preserves_profile_data` y `tests/test_session_lifecycle.py::test_failed_revocation_commit_keeps_the_token_active`.
- HTTP local de eliminación y aislamiento: `tests/test_owner_isolation.py::test_profile_deletion_removes_only_authenticated_owner_graph`.
- Integración PostgreSQL existente: `tests/integration/test_session_lifecycle.py::test_concurrent_rotations_of_the_same_bearer_allow_only_one_replacement`. La evidencia reportada por el PR #10 se distingue de las comprobaciones locales en [limitaciones y riesgos](../limitations-and-risks.md#evidencia-de-validación-y-alcance-temporal); no se ejecuta PostgreSQL en esta actualización.

## Limitación

No existe recuperación entre instalaciones o dispositivos.
