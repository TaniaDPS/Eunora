# P-14 — Apoyo en contexto

Requiere el backend P-14 (`POST /support/context`), sin nueva migración desde P-13.
En modo API, Inicio y preparación muestran mensajes activos de inicio compatibles
con el objetivo/intención. El detalle de una intervención muestra su mensaje propio;
desvío tiene prioridad cuando su métrica registra ese contexto y está habilitado.
Los mensajes se reconsultan al editar/desactivar y al volver a primer plano.
La preparación de foco oculta mensaje contextual y recomendación al salir de
`resumed`, invalida respuestas pendientes y vuelve a consultar la actividad vigente
al reanudar. Solo aplica la respuesta más reciente. Conserva el preset, la duración
personalizada, la preferencia local y el texto personal en edición; al disponer
retira su observador de ciclo de vida.

Una instancia compartida serializa las reservas por servidor/perfil. Persiste antes
de entregar, excluye cada mensaje durante 24 h y respeta el máximo configurado en ese
intervalo. No guarda contenido personal en ese registro y no concede consentimiento.
Son reservas conservadoras locales; cancelar una pantalla puede consumir una, y no
constituyen una cuota entre dispositivos ni una confirmación de visualización.

La sugerencia por reglas se muestra con fundamento y fuente. En preparación, hace
falta evidencia de tres sesiones completas en dos fechas de los últimos 14 días;
sin ella no se muestra 30/10 como recomendación aprendida. El preset y la duración
personalizada siguen siendo elecciones de la persona. En intervención se distingue
una pausa opcional basada en su ventana de uso de una pausa realmente completada.
Los mensajes escritos para una sesión, el borrador de apoyo del objetivo y las notas
siguen locales y separados de la selección programada.

Validación inicial del SHA `0402538`: 50 pruebas aprobadas, incluyendo reservas simultáneas, reinicio,
partición API/perfil, límite, ausencia, cambio de perfil durante HTTP, HTTP sin notas,
recuperación de errores, foco/navegación y pantalla a 320 px. Calidad y SHA finales
en el PR; una regresión adicional conserva el motivo real cuando no hay mensaje por
preferencias deshabilitadas. Formato: 280 archivos; análisis estático sin incidencias
tras corregir los avisos del test. CI Android completo pendiente, sin reejecución
manual ni pruebas físicas.

Corrección de revisión #21: cinco regresiones nuevas de ciclo de vida y selector
API verifican ocultación/actualización, mensaje desactivado, evidencia retirada,
controles y edición a 320 px, descarte de respuestas tardías y limpieza de
observadores/listeners mediante ausencia de nuevas peticiones tras `dispose`.
Se mantiene la serialización y partición de `ApiContextSupport`. La evidencia local
nueva y el CI de su SHA se registran en el PR, sin atribuirle los resultados previos.
En la corrección: **500 pruebas aprobadas y 1 omitida** (API live opcional), cinco
regresiones nuevas aprobadas, formato de 281 archivos y `flutter analyze` sin
incidencias. Build Android en modo API y emuladores 24/33/36 se comprueban mediante
el nuevo CI automático; su resultado queda pendiente hasta revisión posterior.
