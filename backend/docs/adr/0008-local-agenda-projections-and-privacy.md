# ADR-0008: agenda local, proyecciones y privacidad

[BE-15](../be15-synced-content.md) amplía este contrato para cuentas
registradas con elección informada. El contenido de una tarea o hábito
se lee desde su fuente. Una actividad personal puede guardar su título,
categoría, objetivo y estimación cuando no existe intervalo.

Fecha: 2026-11-02. Estado: aceptado para BE-S25.

## Contexto

Flutter necesita agenda diaria, calendario y elementos sin horario sin cambiar el
significado de Intention, GuidingIntention, Goal, GoalTask o Habit. BE-S24 proporciona
tareas y relación opcional hábito–objetivo; BE-S23 proporciona recurrencia y fechas
locales de cumplimiento. Los textos personales permanecen en el dispositivo.

## Decisión

Persistir AgendaItem exclusivamente para personal_activity y goal_task. Mantener
fecha local, ambas horas opcionales sin offset, zona IANA y posición. La etiqueta
personal usa preset/custom_local; una tarea se referencia mediante FK compuesta
de propietario y conserva su etiqueta y completed_at en GoalTask. Una única
planificación activa por tarea se protege con índice parcial. Archivo libera esa
restricción sin archivar el origen.

Reutilizar fingerprint original inmutable, UUID por propietario y lock común de
perfil. Completar/reabrir actualiza la tarea original en la misma transacción.
La eliminación de perfil toma también el lock antes de tocar relaciones, evitando
inversión de orden con las escrituras de agenda. Validar el estado final del PATCH
antes de mutar y conservar timestamps ante solicitudes vacías o marcas idénticas.

Proyectar hábitos desde su configuración actual, sin copias diarias. Agrupar lecturas
de cumplimientos por todo el rango y semanas involucradas. Mantener progreso ISO
semanal y cada zona local; no reinterpretar fechas como instantes UTC. Hábitos con
hora son programados; los flexibles sin hora tienen sección propia. Las tareas sin
planificación activa y sin completar constituyen backlog global.

Limitar calendario a 31 fechas inclusivas. Paginar cada sección con totales explícitos
y orden estable. Consultas por lote evitan N+1. No resolver solapamientos ni generar
recurrencia personal, recordatorios o recomendaciones en BE-S25.

## Consecuencias

El estado de tarea nunca se duplica; una tarea archivada desaparece de vistas aunque
su planificación histórica siga consultable. Las proyecciones históricas utilizan
configuración actual de hábitos, como BE-S23. No se mantiene una instantánea entre
páginas; los cambios concurrentes pueden desplazar elementos. Los totales y la
recurrencia se calculan con lotes en memoria por propietario. Se conservan horas de
pared sin resolución DST. Flutter conserva texto y debe pasar la fecha local.

La migración 0011 no cambia filas previas. Downgrade pierde agenda, conserva orígenes
y cumplimientos. La validación PostgreSQL ocurre en CI; no hay ejecución local en
esta entrega. Contrato completo y límites: [agenda](../agenda.md).
