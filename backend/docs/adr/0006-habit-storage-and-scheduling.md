# ADR-0006: almacenamiento privado y calendario de hábitos

## Contexto y decisión

BE-S23, sobre `2ab186d745d9db3f3a2f1724c0f60739a838e65d`, que integra el PR #27.
Se necesitan hábitos configurables y cumplimiento diario sin almacenar textos personales
ni reutilizar dirección personal, actividad técnica u objetivos todavía inexistentes.

Se crean `Habit` y `HabitCompletion` como entidades separadas. El texto personalizado
es responsabilidad de Flutter conforme a ADR-0001. El backend recibe enums, claves
técnicas acotadas, días ISO, cantidad semanal, hora local y zona IANA. Los esquemas
rechazan campos adicionales y los errores no reproducen el valor recibido.

## Programación y cumplimiento

Se usa máscara de siete bits para días y lista ISO 1–7 en HTTP. daily tiene meta 7,
specific_days tantos objetivos como días y times_per_week una meta 1–7. La hora local
sin offset es opcional. El horario no es un trabajo programado ni crea recordatorios.

Una realización representa una fecha local, no un intervalo ni una señal del detector.
El instante de registro es UTC del servidor. La comparación contra «hoy» usa la zona
del hábito, incluyendo cambios de fecha y horario estacional. Una realización fuera
del día programado es válida y cuenta para su semana ISO de lunes a domingo.

## Transacciones, idempotencia y archivo

Un hash original inmutable permite reconocer replays de creación después de PATCH o
archivo sin restaurar configuraciones viejas. Las mutaciones bloquean perfil y hábito
en ese orden; las claves de cliente son únicas por perfil. Índices únicos evitan dos
cumplimientos para la misma fecha. Una FK compuesta de cumplimiento a hábito y dueño
impide relaciones entre propietarios aunque se omitan los servicios de la API.

PATCH valida todo el estado resultante antes de mutar. DELETE del hábito es lógico e
idempotente, desactiva y conserva historia; no hay restauración por PATCH. El detalle
y el historial siguen disponibles para su dueño. Una baja del perfil usa cascadas.

DELETE de una realización expresa un desmarcado explícito y la elimina físicamente.
No se conserva un ledger de UUID eliminados: tras desmarcar debe usarse otro UUID si
se vuelve a realizar. La creación de nuevas realizaciones se rechaza en hábitos
inactivos/archivados, pero los replays de registros conservados pueden devolverse.

## Resumen y consecuencias

La fecha de consulta es una fecha de calendario local a cada hábito. Se separan hábitos
programados y flexibles, se agregan los registros de la semana ISO y se cuenta el
cumplimiento de los relevantes para ese día. Cero hábitos produce 0 %. El porcentaje
se redondea al entero más cercano (.5 hacia arriba), sin inferir registros vacíos.
La historia consultable se limita a 366 fechas por rango y se pagina.

No se versionan configuraciones; los resúmenes históricos usan la configuración actual
y mantienen intactas las fechas registradas. No se agregan rachas ni objetivos falsos.
El catálogo y texto visible, pantallas, almacenamiento seguro y posibles notificaciones
siguen siendo trabajo móvil. La relación con objetivos queda pendiente de su entidad.

`20261029_0009` es una revisión lineal desde `0008`, sin datos fabricados. Su downgrade
retira solo BE-S23. Las pruebas reales de integridad, concurrencia y migraciones se
ejecutan mediante CI, sin Docker ni PostgreSQL local en esta tarea.

BE-S23 no cambia el detector, sus variables o snapshots, dataset BE-S19, Random Forest,
consentimientos, ni preferencias/frecuencias de BE-S22. Cualquier incorporación de
hábitos a IA requiere BE-S20; BE-S20 y BE-S21 siguen pendientes. Random Forest no está
aprobado para uso real. Se mantiene el nombre técnico Bienestar Digital.

Actualización BE-S24: [ADR-0007](0007-goals-tasks-and-local-content.md) introduce Goal y resuelve la relación opcional pendiente de BE-S23. No cambia los fingerprints sin objetivo.
