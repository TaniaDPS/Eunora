# P-14 — Mensajes de contexto y sugerencias por reglas

`POST /api/v1/support/context` es una consulta autenticada sin escrituras. Recibe
`trigger` (`start`, `intention_deviation`, `intervention`), un objetivo opcional
solo para inicio, una intervención obligatoria para los otros contextos y hasta
100 UUID de mensajes excluidos por repetición. No recibe notas, títulos ni estados
emocionales. Conserva los contratos CRUD de mensajes y la revisión `20261110_0020`.

Solo selecciona mensajes activos propios. Toda relación debe coincidir: objetivo
actual sin archivar y la intención guía vigente. En intervención, las relaciones
proceden de su métrica propia; nunca de UUID de contexto arbitrarios del cliente.
La intervención debe estar pendiente o pospuesta ya vencida y contar con permiso
vigente de procesamiento. Un desvío debe estar registrado por la estrategia; no se
infiere desde un mensaje. Si cumple ambos disparadores, se prioriza desvío.

Prioridad: objetivo+intención, objetivo, intención, general; luego disparador más
específico y antigüedad/UUID. Sin coincidencias devuelve ausencia explícita, sin
texto inventado. Respeta apoyo deshabilitado, pausa, horario silencioso, sugerencias
y límite cero; desvío también respeta su interruptor. No requiere notificaciones
Android para una tarjeta dentro de la app. Editar/desactivar/eliminar conserva el
CRUD; una nueva consulta usa el contenido vigente.

Flutter comparte un selector serial por servidor y perfil. Reserva como máximo un
mensaje por consulta, un mismo mensaje cada 24 h y el límite configurado de mensajes
en 24 h, guardando antes de devolverlo a la pantalla. Son reservas locales para
evitar repetición (no eventos de visualización confirmada ni una cuota global entre
dispositivos). Una pantalla cancelada puede consumir esa reserva conservadoramente.
No hay reenvío de una cola de mensajes ni concesión automática de consentimiento.

Las sugerencias tienen origen `rules`, versión `support-rules-v1`, fuente, tamaño
de muestra y motivo. No son resultados ML ni una duración óptima aprendida:

- Inicio: hasta 100 sesiones completadas `focus-v1` de los últimos 14 días, con
  eventos explícitos, en al menos dos fechas locales y tres sesiones. Se toma la
  mediana del mayor tramo continuo de trabajo de cada sesión (pausas excluidas),
  redondeada a cinco minutos y acotada a 10–60 min. El descanso es una regla del
  20 %, acotada a 3–15 min. La lectura se limita a 20.000 eventos; si los supera,
  no se usa una muestra truncada. Sin muestra suficiente no se devuelve duración.
- Intervención: una ventana íntegra con cobertura completa y al menos 15 min
  observados permite proponer una pausa opcional fija de tres minutos, indicando
  que es una regla de esa ventana, no evidencia de cansancio ni del día completo.

La duración que la persona configura en foco sigue siendo su elección; una
sugerencia no cambia el preset. Inicio y preparación muestran mensajes de inicio;
el detalle de una intervención presenta su mensaje contextual y la pausa con
fundamento. Los mensajes escritos para una sesión y el borrador de apoyo del objetivo
siguen locales, editables y separados de la selección de mensajes programados.
