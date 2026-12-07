# BE-10 · Frecuencias y transición NOT03

Base auditada: `origin/develop`, `5a3390997adecd27669cb7de6274578818e2a238`.
Rama: `feat/intervention-preferences`; destino: `develop`, sin merge ni despliegue.

## Diagnóstico y alcance

`guiding_intentions.py` aplicaba 6/4/1 al activar una intención nueva. ORM y esquema
de preferencias usaban 4 por defecto; perfiles anónimos, cuentas nuevas y el seed
demo heredaban ese equilibrio anterior. Perfil escribe el número independientemente:
`GuidingIntention.suggestion_frequency` registra la elección histórica de esa
activación, no necesariamente la última elección. Los replays ya evitaban reactivar
intenciones o restaurar preferencias; se conserva ese comportamiento.

Se auditaron generación en `metrics.py`, reglas BE-9, entrega BE-3, consentimientos,
rutas, modelos, esquemas, perfiles/cuentas/sesiones, exportación/borrado, Alembic,
readiness y pruebas relacionadas. La generación ya contaba todas las intervenciones
del propietario en una sola ventana móvil de 24 h, bajo el mismo bloqueo del perfil
que preferencias, activaciones y consentimientos. Se conserva ese contador, sus
estados contabilizados y su frontera temporal; no hay cupos por área ni por día civil.

Se leyeron contratos y validaciones BE-8, BE-9 y BE-3, y se auditó estáticamente
Flutter/reminders. El PR #13 ya forma parte de la base. Este cambio no modifica
Flutter/Kotlin, reglas de detección, umbrales de uso/descanso, ML, notificaciones
nativas, captura general ni Railway. No implementa BE-7 ni activa flags.

## Política vigente

| Identificador estable | Etiqueta | Máximo global móvil de 24 h |
| --- | --- | --- |
| `frequent` | Más frecuente | 4 |
| `balanced` | Equilibrada | 2 |
| `calm` | Más tranquila | 1 |

`app/domain/intervention_frequency.py` es la definición operativa compartida.
El default ORM y de los esquemas PUT/PATCH es 2. PATCH omitido no aplica ese default.
Sesiones y cuentas nuevas usan el default ORM; el seed demo deja de fijar el antiguo 4.
Una activación nueva aplica la frecuencia explícita de su payload y conserva los
otros controles, incluso los que deshabilitan sugerencias. Una repetición histórica
no cambia el límite ni la intención vigente. Cambiar solo la frecuencia tampoco
modifica la intención, consentimientos ni `general_rules_valid_from`.

## Preferencias existentes y migración

Es necesaria una migración: cambiar constantes no transforma preferencias persistidas
y reconstruirlas desde la intención activa destruiría elecciones posteriores de Perfil.
Head real previo: `20261206_0027`. La siguiente revisión libre es `20261207_0028`;
actualiza únicamente `intervention_preferences.max_per_24_hours`, sin DDL, columnas,
tablas nuevas ni cambios de `updated_at`, épocas, consentimientos o historial.

| Valor almacenado previo | Almacén tras upgrade | Límite efectivo |
| --- | --- | --- |
| 6 | 4 | 4 |
| 4 | 2 | 2 |
| 1 | 1 | 1 |
| 0 | 0 | 0 |
| 2, 3 | Sin cambios | 2, 3 |
| Otros personalizados mayores de 4 | Sin cambios | 4 |

Un número aislado no prueba que proceda de un preset: un 4 o 6 personalizado también
se reduce mediante esta correspondencia explícita de transición. No se infiere su
procedencia. Los demás personalizados se conservan. El techo efectivo de cuatro se
aplica al generar y se refleja en GET/PUT/PATCH y apoyo contextual. Leer o modificar
otro control no reescribe un personalizado superior a cuatro. La exportación conserva
el número almacenado para no perder información personalizada; no representa un
cupo adicional utilizable. El borrado conserva sus cascadas existentes.

La revisión Alembic evita repetir la transición al repetir `upgrade head`. No hay
conversión histórica durante cada GET ni durante cada escritura. Solo se ejecutaron
migraciones en PostgreSQL 16 desechable, nunca en Railway ni en bases persistentes.
La revisión esperada se sincroniza en readiness, pruebas del head actual y la única
línea correspondiente de Backend CI. Las revisiones y reportes históricos se conservan.

### Downgrade y pérdida de información

El downgrade es deliberadamente un **no-op de datos**: no existe una inversa cierta
y subir 2 a 4 o 4 a 6 inventaría elecciones y aumentaría límites. El esquema no cambia.
Downgradear no restaura números anteriores. La restauración exacta requiere un backup
previo y un procedimiento operativo de recuperación externo a este PR.

Tras un downgrade explícito, reupgrade vuelve a ejecutar la correspondencia: un 6
original pasó a 4 y ese 4 pasará a 2. También puede reducir a 2 un 4 elegido después
del primer upgrade. Esa operación no es un rollback/reintento sin pérdida. La prueba
verifica esta limitación, no simula una restauración exacta. Para conservar preferencias
ya convertidas, mantener la revisión aplicada y corregir hacia delante; no quitar y
reaplicar la revisión como procedimiento habitual de despliegue.

## API y clientes anteriores

Se conservan GET, PUT y PATCH en `/api/v1/profiles/me/intervention-preferences`.
`max_per_24_hours` sigue siendo un número máximo, no un identificador de preset.
El rango de entrada histórico 0–20 se acepta: valores superiores a cuatro se acotan
a cuatro al escribir y la respuesta devuelve el valor realmente aplicado. Fuera de
ese rango se conserva 422. No se añaden endpoints, negociación ni versionados.

```json
{"max_per_24_hours": 6}
```

Ese PUT/PATCH antiguo devuelve y almacena 4; 1 y 0 permanecen 1 y 0. Un 4 enviado
significa **cuatro**, tanto para clientes antiguos como nuevos. No puede distinguirse
si un cliente viejo quería decir «Equilibrada». Un cliente viejo puede pasar de un
equilibrio migrado de dos a cuatro mediante una acción nueva, aunque nunca superará
cuatro. No se convierte automáticamente 4 a 2 en peticiones nuevas. Frontend debe
actualizar etiquetas/mapas y leer la respuesta; la equivalencia de etiquetas antiguas
requiere coordinación con clientes.

PATCH conserva todos los campos omitidos. PUT con solo `max_per_24_hours` también
los conserva, evitando borrar pausa/silencio/zona al cambiar exclusivamente frecuencia.
Los demás PUT históricos conservan el reemplazo de los cinco campos originales;
los campos aditivos omitidos de BE-9 siguen conservándose. Para toggles y frecuencia
usar PATCH parcial, sin reenviar defaults de estilos u otros controles. El bloqueo
por propietario y el commit atómico se conservan.

## Reducciones, historial y entrega

Si ya hay dos intervenciones en las últimas 24 h, bajar a Equilibrada impide una
tercera. Cambiar frecuencia no borra intervenciones ni reinicia la ventana. La
generación concurrente se serializa con el cambio: una decisión anterior al cambio
puede usar el cupo anterior; decisiones posteriores usan el nuevo límite. BE-2,
BE-9 y las estrategias históricas consumen el mismo contador por propietario.

Los avisos ya generados se contabilizaron una vez. Reducir un límite positivo no
invalida por sí solo candidatos pendientes: BE-3 mantiene controles de consentimiento,
contexto, flag, frescura, estilo, pausa, silencio y posposición. Consultar/entregar no
consume otra cuota ni crea intervenciones. Con límite cero se bloquean generación
y elegibilidad de pendientes, sin borrar historia. Los límites locales Android y
sus intentos/recordatorios siguen siendo conceptos separados.

Se conservan supresión persistente, evidencia acumulada, acciones recomendadas,
deduplicación, snapshots y exclusiones de entrenamiento BE-6. BE-8 conserva el
consentimiento ampliado y sus fronteras; BE-9 conserva preferencias específicas.

## Integración pendiente: Tania y Facundo

1. En `core/api/api_settings.dart`, `features/profile/pages/interventions_page.dart`
   y `features/profile/pages/focus_reminders_page.dart`, cambiar mapas, límites y
   etiquetas a 4/2/1. En `features/profile/pages/api_settings_page.dart`, ajustar el
   texto 6/4/1 y el control que permite subir hasta 20; el techo aplicado es 4.
2. En `core/api/api_repositories.dart`, corregir el mapa inverso al cambiar intención:
   4→frequent, 2→balanced, 1→calm. No usar intención histórica como última preferencia.
   Para 0 o personalizados no equivalentes a presets, pedir elección explícita antes
   de una activación; no sustituirlos silenciosamente por balanced.
3. En onboarding (`onboarding_accompaniment_page.dart` y finalización en api_settings),
   conservar la elección hasta el POST de intención y el guardado de preferencias.
   En `mi_intencion_page.dart`, revisar `balanced` fijo para selecciones nuevas.
   Una activación nueva expresa una elección nueva; repetir un UUID histórico no
   restaura frecuencia. Mostrar `max_per_24_hours` devuelto, incluso si fue acotado.
4. Habilitar intervenciones con PATCH del toggle concreto. No restablecer estilo,
   pausa, quiet hours, zona ni preferencias de Tiempo en apps/Sueño. `rest_start/end`
   son descanso; `quiet_start/end` son silencio. Mantener aviso ampliado BE-8 realmente
   presentado y sus consentimientos explícitos.
5. Consumir `general_usage_capture.supported/enabled` de BE-3 junto con consentimiento
   y disponibilidad local, siguiendo [intervention-delivery.md](intervention-delivery.md).
   En `reminder_plan.dart`/LocalReminders, revalidar snapshots y conservar claves de
   ocurrencia. No derivar cupos por categoría ni consumir otra cuota al notificar/posponer.
   El máximo de generación no sustituye el límite nativo de recordatorios.
6. No mostrar intervenciones cotidianas como operativas hasta integrar captura,
   recuperación y entrega. Validar Android onboarding→Perfil→cambio de intención,
   clientes viejos/nuevos, bajas de frecuencia, persistencia, cero y pendientes.

NOT03 avanza en política y garantías backend. La integración frontend y validación
real Android siguen pendientes; no se declara resuelto completamente.

Resultados y reproducción: [validacion-be10.md](validacion-be10.md).
