# Cobertura de producto Eunora y backend — BE-S24

Revisión backend: **30 de octubre de 2026**. Base `59531a1546e787586760c3a586f82adb50aa9b11` (PR #28/BE-S23 fusionado), más BE-S24. No se atribuye implementación a Flutter. La inspección de diseño de abajo corresponde a BE-S22; no se volvió a inspeccionar Figma en BE-S24.

Diseño: [Eunora, página App Screens](https://www.figma.com/design/bEBX5lOqDaAMK5qu9Gt5DK/Eunora?node-id=0-1).
Se inspeccionaron metadatos de la página y contexto/capturas de `57:133`
(`00.4 · Onboarding · Acompañamiento`) y `314:8` (`01.1 · Inicio · Mi intención`).
Para las otras secciones se identificaron pantallas por metadatos; no se afirma una
revisión visual exhaustiva de cada control ni se toma un mockup como prueba funcional.

## Estados

- `implemented`: contrato backend concreto implementado; no certifica entrega móvil.
- `partial`: existe una parte de la capacidad, con brechas explícitas.
- `pending`: no se encontró la capacidad backend requerida.
- `frontend-only`: presentación o almacenamiento que debe permanecer en el cliente.
- `hybrid`: requiere contrato backend y trabajo móvil/local complementario.

Los estados describen capacidades de producto; no agregan historias ni criterios al
catálogo autorizado. La [matriz histórica](traceability.md) conserva sus fuentes.

| Área | Estado | Evidencia backend | Brecha o frontera de responsabilidad |
| --- | --- | --- | --- |
| Onboarding anónimo | hybrid | `/sessions/anonymous`, sesión idempotente con token del cliente, acuse versionado | Presentación de avisos y almacenamiento seguro son móviles; UsageStats real no está integrado aquí |
| Cuentas e inicio de sesión | pending | Sesión anónima no es una cuenta tradicional | Figma muestra creación e inicio de cuenta; faltan esos contratos y recuperación entre dispositivos |
| Dirección personal de «Mi intención» | hybrid | BE-S22: POST/current/historial, área y clave controladas, frecuencia efectiva | Flutter mantiene frases visibles y texto personalizado; no hay adaptación por área de mensajes o consejos |
| Contexto técnico de intención | implemented | POST/GET/listado/PATCH de `/intentions`, categoría, intervalo y estados | No sustituye la dirección personal; no es un calendario completo |
| Enfoque | partial | Alta idempotente, recuperación de foco activo, completar/abandonar; coherencia con intención | Temporizador, descansos entre bloques, subtareas y visualización pertenecen al cliente o siguen pendientes |
| Intervenciones | partial | Métricas agregadas, detección versionada, preferencias, respuestas y feedback | Falta integración móvil real y adaptación contextual completa del diseño |
| Agenda | hybrid | BE-S25: CRUD, hábitos proyectados, día y rango; BE-S26: conflictos, recomendaciones, preview y aplicación exacta | Flutter pendiente; planificación por fecha/zona con selección explícita, sin optimización global o recordatorios |
| Objetivos y tareas | hybrid | BE-S24: diez operaciones protegidas, Goal/GoalTask, progreso agregado, completar/reabrir y archivo; FK de propietario | Flutter debe implementar pantallas y texto local. Sin mensajes contextuales ni foco; BE-S25 agrega planificación en calendario; no se sustituye Intention o GuidingIntention |
| Hábitos | hybrid | BE-S23: nueve operaciones, configuración privada, tres frecuencias, archivo, cumplimientos, resumen diario y semana ISO | Flutter debe implementar pantallas y texto local. BE-S24 agrega goal_id opcional propio; sin push o rachas; hábitos fuera de variables de IA |
| Mensajes | hybrid | BE-S27: CRUD paginado, texto hasta 120, momentos, active y referencias propias a GuidingIntention/Goal; intervenciones separadas | Cliente mapea EunoraMessage a snake_case/content; sin aparición automática, notificaciones ni IA |
| Frase personalizada de intención | frontend-only | `custom_local` registra solo la elección sin contenido | Texto local de Flutter; rechazado por la API conforme a ADR-0001 |
| Ánimo y energía | pending | Sin modelo ni endpoints de check-in | La pantalla y el toggle de onboarding no habilitan captura o persistencia aquí |
| Pausas conscientes | partial | `/exercises` ofrece dos ejercicios fijos | El diseño contiene más pausas; faltan ejecución/registro y correspondencia completa del catálogo |
| Analítica y patrones | partial | Métricas agregadas y resumen móvil de siete días UTC | No hay todos los patrones, detalle de aplicación, progreso, consejos ni gráficos del diseño |
| Privacidad | hybrid | Consentimientos versionados por propósito, aislamiento y borrado en cascada | Permisos Android, texto local, respaldo/retención y validación normativa requieren trabajo adicional |
| Notificaciones | hybrid | Preferencias de intervención, pausas, quiet hours y respuestas pospuestas | Transporte push, permisos del SO, recordatorios de agenda/foco/ánimo y ejecución local no están implementados aquí |
| IA | partial | BE-S17 entrenamiento/evaluación técnica; BE-S18 integración optativa de inferencia; BE-S19 snapshots y extracción consentida; revisión BE-S07 incorporada | Random Forest no está aprobado para uso real. Reglas por defecto. BE-S20 y BE-S21 pendientes; BE-S22 no cambia variables ni genera artefactos |

## Evidencia y límites

La implementación BE-S22 tiene pruebas locales y pruebas PostgreSQL agregadas al CI.
Los resultados concretos de este PR se registran en su descripción y en la sección
BE-S22 de [trazabilidad](traceability.md); no se reutilizan resultados históricos como
si fueran ejecuciones nuevas. No se usó Docker ni se inició PostgreSQL local.

Eunora es el nombre de producto. El cambio técnico global de nombres de paquete,
servicios o base de datos no se realiza en BE-S22. La selección de dirección personal
no habilita entrenamiento ni convierte el score del detector en probabilidad.

BE-S23 se contrasta con el alcance escrito de la tarea; no se modificó ni volvió a inspeccionar Figma o Flutter. La inspección de diseño anterior se conserva como evidencia de BE-S22. La integración PostgreSQL de BE-S23 se valida mediante CI; los resultados se distinguen en el PR y la trazabilidad.

BE-S24 se contrasta con su tarea escrita. [Objetivos y tareas](goals.md) implementa el backend y relación de hábitos, sin certificar entrega móvil ni mensajes personales. PostgreSQL se valida exclusivamente en CI.

BE-S25 implementa el backend de agenda según su tarea escrita: actividades con/sin hora, planificación de tareas, proyecciones de hábitos, día y calendario acotado. Flutter conserva textos y debe implementar pantallas; no se inspeccionó ni modificó Figma/Flutter. BE-S26 continúa el mismo [contrato](agenda.md#replanificación-revisable-be-s26) con propuestas de replanificación y confirmación explícita, sin modificar el repositorio Flutter ni BE-S27/BE-S29.
