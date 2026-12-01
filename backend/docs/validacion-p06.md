# P-06 — Objetivos, tareas y hábitos conectados

Fecha: **7 de noviembre de 2026**. Implementación técnica preparada para revisión.
Bases confirmadas: backend `1b936af`, merge #39; Flutter `425b67d`, merge #11.
Implementación Flutter en la rama `codex/p06-goals-habits` de
`FacundoLazo71/eunora-frontend`. Este PR backend solo mantiene documentación.

## Alcance

La revisión confirmó que BE-S23/BE-S24 ya implementan propietario, paginación,
creación idempotente, completar/reabrir, archivo y realizaciones. Se reutilizan
sus endpoints y validaciones. No cambian Python, contratos wire, OpenAPI,
migraciones, dependencias ni variables ML.

P-00 fija como locales el título, categoría visual, duración, fecha informativa
y frase de apoyo del objetivo. Continúan en LocalContent, separados por API/perfil.
P-06 no agrega columnas remotas para esos datos ni promete alertas remotas de vencimiento.

## Comportamiento comprobable

- El objetivo toma su finalización de `completed_at`, elegida explícitamente en el
  editor y enviada con el PATCH existente. Completar todas las tareas muestra 100%
  de progreso y conserva el objetivo activo. Reabrir conserva las tareas; sin
  tareas el progreso es 0. Los contadores de objetivos usan esa misma semántica.
- Guardar un objetivo conserva textos y correspondencias de UUID. Al recuperar
  una tarea creada con respuesta perdida se busca por su clave cliente antes de
  aplicar posición/estado actuales; cambiar el orden no repite el POST con otro
  fingerprint. Solo se envían PATCH de tareas que requieren un cambio.
- El archivo de objetivos se presenta como tal y conserva tareas y vínculos.
  Los errores dejan el editor disponible para reintentar. Una referencia archivada
  se presenta como no disponible y no se reactiva desde una edición antigua.
- Hábitos reutiliza su formulario para editar frecuencia, días/cantidad, horario,
  vínculo y activación. Conserva zona, precisión del horario, texto y realizaciones
  al editar otra propiedad. Los hábitos inactivos siguen accesibles en «Ver todos».
- Un alta de hábito con respuesta perdida se reconcilia por UUID cliente en las
  páginas existentes y se modifica por PATCH; cambiar la frecuencia no cambia
  el contenido de un POST anterior. El archivo preserva cumplimientos y desactiva.
- Marcar/desmarcar mantiene el protocolo existente: repetir la misma realización
  usa su UUID; después de desmarcar, una realización nueva usa otra clave. Un error
  no se muestra como éxito. No se crea una cola general de operaciones en P-06.
- La consulta de cumplimientos pide explícitamente hasta 366 fechas y pagina.
  Se presentan fechas realmente registradas. La meta/progreso semanal se evalúa
  con configuración actual y el total puede superar la meta; no se inventan vigencias
  ni se reescriben fechas al editar la frecuencia. Los resúmenes diarios incluyen
  programados y flexibles, conforme al backend, sin asignar horario fijo a estos últimos.
- Al recuperar foco, las tareas se actualizan desde GoalTask para reflejar checks
  realizados en otra pantalla. El fin de foco sigue separado del fin de objetivo.

## Evidencia y límites

Validación local final: **338 pruebas Flutter aprobadas, una prueba live omitida**
(37 s). Incluye ocho pruebas nuevas de protocolo, siete de pantalla y una de
refresco de tareas en foco. Se conserva la suite completa restante. Formato y
análisis finales se registran con el CI del PR; el esquema API sigue sin cambios.

Las pruebas nuevas de protocolo ejercitan finalización explícita y reapertura,
metadatos privados tras recrear repositorios, orden de tareas tras respuesta perdida,
reconciliación de hábito en segunda página, zona e historia al editar, realizaciones
sin duplicados y archivo sin pérdida de vínculos. También verifican que un replay
de hábito archivado no se presente como éxito y que una edición antigua no recree
una tarea remota archivada. Las de pantalla recorren cierre
explícito, archivo/error/reintento, edición y consulta de cumplimientos.
Se actualizan las expectativas demo que inferían cierre desde tareas o excluían
flexibles del resumen; se comprueba el nuevo resultado y se conserva el resto de regresiones.
Resultados finales y CI se registran en el PR.

No se ejecuta la prueba live ni Android físico en este entorno. El Android SDK
local no estaba disponible en P-05; la compilación APK API se verifica en CI.
La captura de uso, avisos, agenda completa, series analíticas, vigencias de horarios
y cola general mantienen sus tareas P-07/P-13/P-15/P-16/P-19. Esta evidencia técnica
no certifica por sí sola C02/C03, la matriz Android ni la entrega al 90%.
P-07 no comienza hasta confirmar la entrega; no se fusionan automáticamente los PR.
