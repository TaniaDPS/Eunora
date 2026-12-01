# BE-S01 — Actualización de intenciones

Alcance BE-S22: `Intention` sigue siendo el contexto técnico y temporal del detector. La dirección personal de Eunora usa `GuidingIntention`, entidad separada; véase [ADR-0005](adr/0005-guiding-intentions.md).

`PATCH /api/v1/intentions/{intention_id}` requiere la credencial Bearer de una
sesión anónima vigente. La búsqueda filtra conjuntamente el UUID de la intención
y el perfil autenticado; el cuerpo nunca permite seleccionar otro propietario.

## Cuerpo parcial

Se admiten únicamente los campos del contrato existente:

- `category` y `category_taxonomy_version`: valores de la taxonomía del dominio;
  deben enviarse juntos y no admiten `null`.
- `starts_at`: fecha con zona horaria, no admite `null`.
- `ends_at`: fecha con zona horaria o `null` para quitar el final planificado.
- `status`: valor del enum existente (`planned`, `completed`, `cancelled`), no
  admite `null`. BE-S01 conserva este contrato sin agregar reglas de transición;
  esas reglas corresponden a BE-S02.

Las reglas de estados vigentes se describen en [BE-S02](intention-states.md).

Los campos omitidos conservan su valor. Un objeto vacío es una actualización sin
cambios. `id`, `profile_id`, `created_at`, `updated_at`, texto libre y cualquier
campo ajeno al esquema se rechazan con `422`.

La validación combina las fechas enviadas con las almacenadas antes de mutar el
objeto. Si existe `ends_at`, debe ser estrictamente posterior a `starts_at`, como
en la creación. No se añaden límites de duración o de fecha futura que el dominio
actual no exige para intenciones.

```json
{
  "category": "work",
  "category_taxonomy_version": "categories-provisional-v1",
  "ends_at": "2026-10-02T15:00:00Z"
}
```

## Respuestas

- `200`: `IntentionRead`, después de `commit` y `refresh` asíncronos. Contiene
  `id`, categoría y versión, fechas, estado y timestamps; no expone `profile_id`.
- `401`: sesión ausente, inválida o revocada, con `WWW-Authenticate: Bearer`.
- `404`: intención inexistente o ajena, con la misma respuesta en ambos casos:
  `{"error":{"code":"not_found","message":"Intention was not found"}}`.
- `422`: datos inválidos, campos adicionales o horario final inconsistente;
  mantiene el formato `validation_error` del proyecto.

## Verificación

`tests/test_intention_update.py` verifica el endpoint, las validaciones y las
llamadas asíncronas con una sesión simulada. `tests/test_openapi_contract.py`
verifica el contrato público y la autenticación declarada.

`tests/integration/test_intention_update.py` usa sesiones anónimas reales y el
fixture PostgreSQL existente. Consulta los cambios desde una sesión de base de
datos distinta, comprueba el aislamiento y verifica que solicitudes rechazadas
no alteran los datos. Para ejecutarlo, usa los comandos de integración del
README con una base exclusiva cuyo nombre termine en `_test`.
