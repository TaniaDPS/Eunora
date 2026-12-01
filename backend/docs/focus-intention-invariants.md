# P-08 — Invariantes entre intención y sesión de foco

## Decisiones del MVP

Una sesión de foco puede crearse sin intención vinculada.

Cuando se vincula a una intención, esta debe:
- Pertenecer al perfil autenticado.
- Encontrarse en estado `planned`.
- Haber alcanzado su hora de inicio.
- No haber superado su hora de término, si existe.
- Tener tiempo restante suficiente para la duración planificada del foco.

El intervalo de una intención es [starts_at, ends_at):
el inicio es inclusivo y el término exclusivo.
Un `ends_at` nulo representa un intervalo abierto.

## Categoría

La categoría y versión de taxonomía del foco vinculado
deben coincidir con las de su intención.

El backend utiliza los valores almacenados en la intención
al crear la sesión. Los valores enviados por el cliente
se verifican para impedir inconsistencias.

No se permiten excepciones de categoría en el MVP.
Un foco independiente puede utilizar su propia categoría.

La categoría almacenada en una sesión es una fotografía
del momento de creación. Los cambios posteriores de la
intención no modifican retroactivamente la sesión.

## Estados

Las intenciones `cancelled` y `completed` no admiten
nuevas sesiones vinculadas.

Cancelar o completar una intención no finaliza
automáticamente las sesiones de foco ya existentes.

Las sesiones activas pueden finalizar con su flujo normal.

No existen transiciones automáticas de estado basadas
únicamente en el paso del tiempo.

## Contrato HTTP

POST /api/v1/focus-sessions

- 201: sesión creada correctamente.
- 401: autenticación ausente o inválida.
- 404: intención inexistente o ajena.
- 409: estado, horario, duración o categoría incompatibles.
- 422: cuerpo inválido.

La búsqueda de una intención vinculada filtra por UUID
y perfil autenticado, utilizando SELECT FOR UPDATE.

La actualización de intenciones utiliza el mismo bloqueo,
permitiendo serializar ambas operaciones en PostgreSQL.

## Alcance

No se modifican las tablas ni los esquemas de entrada.
No se requiere migración Alembic.

La validación se aplica a nuevas sesiones.
Las sesiones históricas no se modifican.