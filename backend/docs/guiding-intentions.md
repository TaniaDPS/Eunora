# BE-S22: contrato de intención personal de Eunora

Esta entidad expresa una dirección personal. `/intentions` conserva su significado
de actividad técnica y temporal. Véase [ADR-0005](adr/0005-guiding-intentions.md).

## Solicitud y respuesta

Las tres operaciones requieren Bearer del propietario:

| Operación | Resultado |
| --- | --- |
| `POST /api/v1/guiding-intentions` | 201 activación nueva; 200 replay; 409 clave reutilizada con cambios |
| `GET /api/v1/guiding-intentions/current` | 200 fila vigente propia; 404 si no existe |
| `GET /api/v1/guiding-intentions` | 200 historial propio paginado |

```json
{
  "client_guiding_intention_id": "2b53575d-4066-4c05-a347-f1611bd42e41",
  "area": "social_media",
  "statement_kind": "preset",
  "statement_key": "social_media.mindful_use.v1",
  "suggestion_frequency": "balanced"
}
```

La clave de ejemplo ilustra el formato técnico, no un catálogo de producto aprobado.
Áreas: `social_media`, `focus_study`, `rest`, `organization_goals`,
`emotional_wellbeing`, `other`. Frecuencias: `frequent`, `balanced`, `calm`.
Para `custom_local`, omitir `statement_key` o enviar NULL; nunca enviar el texto.
Claves predefinidas: 1–64 caracteres y patrón `^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$`.

La respuesta agrega `id`, `started_at`, `ended_at`, `created_at`, `updated_at`.
No devuelve `profile_id`. El servidor establece todos los tiempos y el propietario.
Campos adicionales, texto libre, UUID inválidos y combinaciones inválidas devuelven 422.

## Activación, reintentos y frecuencia

Una nueva activación cierra la anterior en el mismo instante de inicio, conserva
historial y cambia solo `InterventionPreference.max_per_24_hours`:

| Frecuencia | Máximo móvil en 24 horas |
| --- | --- |
| frequent | 4 |
| balanced | 2 |
| calm | 1 |

Política vigente BE-10: [transición de preferencias, clientes y migración](intervention-preferences.md).

Se preservan `paused_until`, `quiet_start`, `quiet_end` y `time_zone`; si no existe
preferencia se crea con los defaults actuales. `calm` es un límite, no una garantía
de severidad, una probabilidad ni una nueva regla del detector. El PUT de preferencias
continúa siendo una modificación independiente posterior; el replay no la sobrescribe.

La comparación idempotente usa área, tipo, clave y frecuencia, con campos opcionales
normalizados por el esquema. Reintentar una fila histórica devuelve esa fila cerrada:
no reactiva su intención. El UUID del cliente está acotado al perfil autenticado.
Una activación consume cuota `guiding-intention-write`, 60 solicitudes por ventana
de una hora cuando el limitador está activo; devuelve 429/503 según el contrato común.

## Historial y métricas

Paginación común: `limit=50`, máximo 100, `offset=0`; orden
`started_at DESC, id DESC`, cabeceras `X-Total-Count`, `X-Limit`, `X-Offset`.
No hay borrado individual ni edición de una dirección histórica.

El identificador en `UsageMetricRead` se deriva, nunca se acepta en `UsageMetricCreate`.
Debe contenerse completamente la ventana en el intervalo personal del mismo usuario.
Cruzar un cambio o no tener coincidencia produce NULL. Una métrica antigua anterior
a BE-S22 conserva NULL sin backfill. El contexto técnico del detector sigue siendo
una `Intention` o una `FocusSession`, y una dirección personal no lo sustituye.

## Persistencia y validación

Migración `20261029_0008`, desde `20261025_0007`: nueva tabla, unicidad de cliente,
índice de historial, índice único parcial de vigencia, checks y FK de métricas
`ON DELETE SET NULL`. Sin backfill ni modificaciones de snapshots o intenciones técnicas.
El downgrade retira las relaciones y la tabla nuevas; descarta datos exclusivos de
BE-S22, conservando las filas y snapshots que existían antes de la actualización.

Pruebas locales: `tests/test_guiding_intentions.py`. Transacciones y migraciones reales:
`tests/integration/test_guiding_intentions.py`, ejecutadas por CI. La existencia de
estas pruebas no implica ejecución PostgreSQL local. Ver [trazabilidad](traceability.md).
