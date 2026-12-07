# ADR-0005: separar dirección personal y contexto técnico de detección

## Estado y contexto

Implementado técnicamente en BE-S22; revisión de producto del 29 de octubre de 2026.
Base de backend: `faec5d5c659a5def08b9c97ec3ef5ca9c4649e77` de `origin/main`.
La integración PostgreSQL se valida por el CI del PR, sin Docker ni PostgreSQL local.

Figma [Eunora](https://www.figma.com/design/bEBX5lOqDaAMK5qu9Gt5DK/Eunora?node-id=0-1)
distingue una dirección personal en `00.4 · Onboarding · Acompañamiento` (`57:133`)
y `01.1 · Inicio · Mi intención` (`314:8`) de una actividad con categoría y horario.
Se inspeccionaron el contexto de diseño y las capturas de ambas pantallas. Los textos
visuales orientan el producto; no prueban capacidades implementadas en la aplicación.

## Decisión

Conservar `Intention` con sus campos y estados: contexto técnico, temporal y categórico
para foco, métricas y detector. No convertir `social_media` en una categoría observada,
ni reutilizar `improvement_areas` como historial de dirección personal.

Crear `GuidingIntention`, propia del perfil, con UUID de servidor y UUID idempotente
del cliente, área y frecuencia controladas, tipo de frase y clave técnica opcional.
Sus intervalos empiezan con hora UTC del servidor y terminan al activar otra dirección.
No se generan filas para perfiles ni métricas históricas durante la migración.

## Minimización y texto local

Se conserva [ADR-0001](0001-data-boundary.md). `preset` requiere una `statement_key`
estable; `custom_local` no permite una clave distinta de NULL. La frase escrita por
el usuario permanece en Flutter y su almacenamiento local. La API prohíbe campos
adicionales como `statement_text`, `title` y `description` y no registra sus valores.

La clave admite 1–64 caracteres, comienza con letra ASCII minúscula y contiene segmentos
alfanuméricos separados por un punto, guion o guion bajo. No se almacena el texto visible
de una frase predefinida. El catálogo de claves y sus traducciones se mantiene en el
cliente; una clave sintácticamente válida no acredita pertenencia a un catálogo aprobado.

## Historia, idempotencia y concurrencia

Un índice único parcial por perfil con `ended_at IS NULL` impide dos filas vigentes.
Una restricción única por perfil y UUID de cliente impide duplicaciones de reintentos.
La activación bloquea la fila del perfil, comprueba primero replay/conflicto, cierra la
fila previa, hace flush de ese cierre y crea la nueva en una sola transacción.
Un fallo revierte también el cierre y la frecuencia. El final anterior coincide con
el inicio siguiente y debe ser estrictamente posterior al inicio anterior. Si el reloj
no avanza, se conserva monotonía incrementando un microsegundo.

El replay retorna 200 con la fila existente, incluso histórica, y no cambia vigencia,
timestamps ni preferencias. Contenido distinto para la misma clave devuelve 409.
La eliminación del perfil borra las intenciones personales en cascada.

## Efecto de frecuencia

La decisión original asignaba `max_per_24_hours`: frequent=6, balanced=4, calm=1.
BE-10 sustituye esos valores operativos por 4/2/1; ver [transición](../intervention-preferences.md).
Conserva pausa, horario silencioso y zona horaria. Si faltan preferencias, crea las
predeterminadas del modelo. La actualización se confirma junto con la activación.
Un replay no revierte cambios posteriores de preferencias.

`calm` limita frecuencia; no promete intervenir únicamente en situaciones graves,
no mide severidad y no representa una probabilidad. El score conserva su significado
actual y no se incorpora al cálculo del límite.

## Asociación con métricas

`UsageMetric.guiding_intention_id` es nullable y se deriva por propietario e intervalo:
`started_at <= window_start` y `ended_at IS NULL OR ended_at >= window_end`.
El cliente no puede enviarlo. Una ventana que cruza un cambio queda sin asociación.
Los límites exactos están permitidos. La FK usa `ON DELETE SET NULL`; la asociación
de un replay y los snapshots existentes permanecen intactos.

Compartir el lock del perfil entre activación y escritura de métricas evita asignar
durante una activación parcialmente confirmada. No se recalculan asociaciones de
métricas ya almacenadas. Una ventana futura tolerada por clock skew podría conservar
una asociación anterior aunque después se cambie la dirección: la asociación describe
el estado confirmado al ingreso, no una reconstrucción retroactiva.

## IA y consecuencias

La intención personal por sí sola no habilita contexto técnico ni cambia decisiones
del detector. No se alteran `DetectionInput`, `FEATURE_NAMES`, `FEATURE_VERSION`,
feature snapshots, artefactos ni el dataset de BE-S19. BE-S20 decidirá si incorporar
esta dirección a variables de IA. BE-S20 y BE-S21 continúan pendientes.

BE-S07 ya tiene implementación técnica revisada; no se declara pausada. Existen reglas
provisionales y una integración optativa de Random Forest con carga validada de artefacto.
Random Forest no está aprobado para uso real; BE-S22 no lo activa ni entrena modelos.

Flutter debe persistir UUID de reintento, texto personalizado y catálogo de frases,
consultar `/guiding-intentions/current` y tratar 404 como ausencia de dirección.
No se modifica el repositorio móvil en esta tarea. La promesa visual de adaptar mensajes
y consejos por área aún no se implementa: el efecto real de BE-S22 es el límite de
frecuencia y la trazabilidad temporal de métricas.
