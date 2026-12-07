# Plan de implementación de Eunora: primera entrega al 90% y machine learning

Actualización: **12 de noviembre de 2026**. Estado: **P-00 a P-17 fusionados;
P-18 en validación de staging HTTPS. El 90% sigue sin certificarse**.

P-17 se integró en backend #51 y frontend #25. La evidencia operativa de P-18,
incluidos backups aplazados por el usuario, está en
[staging Railway](p18-railway-staging.md).

P-14 fue integrado en backend #48 (`2ff7891`) y frontend #21 (`d31630e`).
El PR visual frontend #22 (`b9a1e3b`) se integró conservando esa funcionalidad;
P-15 quedó integrado en backend #49 y frontend #23. P-16 parte de esos `main`,
sin incorporar cuentas ni ampliar el alcance ML. P-16 fue fusionado en backend #50
y frontend #24. P-17 se documenta en [privacidad y retención](p17-privacidad-retencion.md).

Por instrucción del usuario, no se solicitan nuevas pruebas físicas hasta confirmar
aproximadamente el 80% funcional y preparar una ronda concentrada de compatibilidad.
Los pendientes físicos se registran sin bloquear cada PR, salvo un riesgo P0/P1 que
no pueda comprobarse mediante pruebas automatizadas, PostgreSQL o emuladores del CI.

### Incidencia abierta: foco al salir de Eunora

Reportada por el usuario el **12 de noviembre de 2026**, en emulador: después de
iniciar un foco y pasar a Instagram u otra aplicación, el foco parece pausarse y
no se reciben avisos ni intervenciones durante el uso de esas aplicaciones.

**Esperado:** salir de Eunora no pausa por sí solo una sesión de foco activa;
al volver, el tiempo y estado deben ser coherentes. Captura, envío, evaluación y
entrega de avisos deben comprobarse por separado en segundo plano, respetando
permiso, consentimiento, cobertura, preferencias y condiciones de intervención.
Abrir otra aplicación no implica necesariamente que corresponda una intervención.

**Corrección en desarrollo para P-19/P-20:** el arranque seleccionaba `demo` y su
temporizador se pausaba explícitamente al salir. El arranque pasa a API/Railway sin
datos precargados; foco y descanso conservan el reloj al cambiar de aplicación.
Se añade aviso Android del foco confirmado y una prueba local de aviso a 10 segundos,
identificada como prueba, sin fabricar métricas ni intervenciones del backend.
Captura/envío/intervención conservan permisos y reglas; validación nativa en CI.
No requiere una nueva prueba en teléfono físico.

Este documento convierte la revisión del backend y su integración Flutter en tareas
ejecutables. Los contratos nuevos, pesos y objetivos de evaluación que aparecen abajo
son propuestas de esta entrega, no capacidades ya existentes ni requisitos históricos
del Anexo 3. Los identificadores `P-*` y `ML-*` no sustituyen la numeración BE-S.

## 1. Alcance confirmado y resultado esperado

El usuario confirmó dos condiciones durante la preparación:

- La sesión anónima se mantiene opcional. El **12 de noviembre** el usuario amplió
  el alcance para implementar **correo y contraseña ahora**, con recuperación del
  mismo perfil al iniciar sesión. Google se aplaza por instrucción posterior del
  usuario; no se incorpora Firebase. La activación requiere migración/backend
  actualizado en Railway. [Contrato de acceso](auth-email.md).
- **No hay dataset real disponible**: por ahora existen datos sintéticos de pruebas.

La entrega incluye onboarding, intención personal, objetivos/tareas, hábitos, agenda y
replanificación, foco, uso agregado real de Android, intervenciones, pausas, bienestar,
estadísticas, mensajes, preferencias, avisos locales, privacidad y persistencia/reintentos.
ML forma parte del objetivo; no se considera terminado por instalar scikit-learn.

Hay dos hitos distintos:

1. **Aplicación y ML técnicamente implementados:** circuito ejecutable con datos
   sintéticos identificados, entrenamiento reproducible, artefacto validado, integración
   y pruebas. Permite una demostración técnica, no acreditar eficacia real.
2. **Entrega al menos al 90% con ML apto para decidir intervenciones:** además del
   código, dataset consentido, evaluación independiente y piloto satisfactorios.
   Sin esos datos, el segundo hito sigue pendiente aunque el código esté completo.

Las reglas existentes permiten operar la app mientras se reúnen datos. Un modelo
experimental puede evaluarse sin que sus predicciones generen intervenciones.

## 2. Revisión actual del backend y evidencia

Base revisada: backend `5ff246a`, rama `dev/sebastian`; frontend local
`.tools/eunora-frontend`, commit `14bee2d`, rama `dev/sebastian-api-integration`.
No se actualizaron referencias remotas ni se inspeccionó Figma en esta revisión.

Se revisaron el registro de rutas, contratos, modelos, servicios de producto, módulos
ML, migraciones disponibles, configuración, CI y adaptadores Flutter. Esta es una
revisión de implementación y brechas; no certifica ausencia de defectos ni un despliegue.

Comprobaciones de la revisión base (evidencia histórica):

| Comprobación | Resultado y alcance |
| --- | --- |
| OpenAPI generado desde `app.main` | **67 operaciones**, **64 protegidas**; `/metrics` es una ruta operativa adicional excluida del esquema |
| Metadatos SQLAlchemy | **20 tablas** registradas |
| `alembic heads` | Una cabeza: **`20261102_0014`**; inspección de scripts, sin migrar una base |
| `pytest -m 'not integration' -q` | **1.695 passed, 270 deselected**, 146,05 s |
| `ruff check --no-cache app tests alembic scripts` | Aprobado |
| `ruff format --check --no-cache app tests alembic scripts` | Aprobado, 165 archivos |
| `mypy app` | Aprobado, 87 archivos fuente |
| PostgreSQL real, Android físico y staging | **No ejecutados en esta revisión** |

Los registros Flutter anteriores conservan pruebas aprobadas y una comprobación web
de sesión/restauración. Son evidencia histórica; no se presentan como ejecuciones
nuevas ni como pruebas en Android. El CI backend contiene integración PostgreSQL,
pero su existencia no equivale a verificar aquí el resultado remoto actual.

### Inventario completo por módulo de API

Los conteos siguientes suman las 67 operaciones de OpenAPI. «Existe» significa código
backend presente; para cerrar una entrega también debe funcionar su cliente.

| Módulo y operaciones | Estado backend revisado | Trabajo pendiente para esta entrega |
| --- | --- | --- |
| [Sesiones](../app/api/routes/sessions.py), 4 | Alta idempotente, consulta, rotación y revocación anónimas | Completar controles móviles, recuperación tras respuesta perdida y UX ante credencial inválida |
| [Perfil](../app/api/routes/profiles.py), 3 | Lectura, áreas de mejora y borrado con recibo | Conectar onboarding/borrado; exportación propia ausente |
| [Intenciones técnicas](../app/api/routes/intentions.py), 4 | Crear/listar/detalle/editar y estados | Crear contexto técnico desde foco; no confundirlo con dirección personal |
| [Intención personal](../app/api/routes/guiding_intentions.py), 3 | Activación idempotente, actual, historia y frecuencia | Conservar la frecuencia elegida; frases locales; asociación comprensible en UI |
| [Objetivos y tareas](../app/api/routes/goals.py), 10 | CRUD/archivo, estados explícitos, tareas y progreso | Resolver completitud frontend/backend, sincronizar checks de foco y metadatos locales |
| [Hábitos](../app/api/routes/habits.py), 9 | Frecuencias, zona, archivo, cumplimientos e historia | Completar interacción móvil/avisos; definir semántica histórica al editar configuración |
| [Agenda](../app/api/routes/agenda.py), 8 | CRUD, día/rango, proyecciones y sin horario | Presentar todas las fuentes, usar `goal_task_id` real, paginar y respetar fecha/zona |
| [Replanificación](../app/api/routes/agenda_planning.py), 3 | Conflictos, preview firmado y aplicación idempotente | Conectar UI; manejar preview vencido/obsoleto y confirmar movimientos concretos |
| [Foco](../app/api/routes/focus.py), 3 | Alta idempotente, activo y fin completado/abandonado | Faltan pausa/reanudación, tiempo efectivo, historial/detalle y fin recuperable |
| [Métricas](../app/api/routes/usage.py), 2 | Recepción/listado, consentimiento, contexto, idempotencia y ventanas | Captura Android, cola, frecuencia de envío y soporte del nuevo estado de foco |
| [Intervenciones](../app/api/routes/interventions.py), 4 | Listado, respuestas, historia y feedback | Mapear todos los estados, entregar a UI y distinguir aceptación de pausa ejecutada |
| [Preferencias](../app/api/routes/preferences.py), 2 | Pausa temporal, quiet hours, zona y límite móvil de 24 h | Persistir controles visibles por disparador/apoyo y aplicarlos en generación/entrega |
| [Privacidad](../app/api/routes/privacy.py), 3 | Eventos, estados y versiones por propósito | Integrar pantalla/recolector; incluir los módulos nuevos en borrado/retención/exportación |
| [Resumen](../app/api/routes/summaries.py), 1 | Ventana móvil de siete días UTC | Rangos/series locales, fuentes históricas, minutos reales y ausencia de dato |
| [Ejercicios](../app/api/routes/exercises.py), 1 | Dos ejercicios fijos | Alinear diez pausas Flutter y registrar ejecución, abandono y resultado |
| [Mensajes](../app/api/routes/personal_messages.py), 5 | CRUD, momentos, activo y referencias propias | Selección/presentación automática, reintento seguro de creación y edición completa |
| [Salud](../app/api/routes/health.py), 2 | Liveness y readiness con revisión Alembic | Comprobar entorno desplegado, migraciones y operación real |

### Capacidades transversales y ausentes

- Ya existen aislamiento por propietario, validaciones estrictas, paginación,
  errores comunes, locks, límites de solicitudes, logs reducidos y métricas HTTP.
  Las ampliaciones deben conservar estas garantías.
- No hay tablas de check-in, ejecución de pausas, eventos de foco ni registro de
  versiones/despliegues ML. Se necesitan contratos y migraciones específicos.
- No hay transporte push ni planificador de avisos. Se propone **notificación local
  Android** para esta versión; no crear un backend push innecesario.
- No hay exportación de datos del usuario ni política automática completa de retención.
- El frontend en modo API conecta algunos repositorios; foco/analítica aún no tienen
  una implementación remota completa. El modo predeterminado sigue siendo `demo`.
- El manifiesto Android principal no declara `INTERNET`. El CI Flutter compila un
  APK debug sin seleccionar modo API. No hay evidencia nueva de APK release funcional.
- Hay decisiones demostrativas de cuentas/permisos y contadores fijos. Deben salir
  del recorrido de esta versión o sustituirse por comportamiento/datos reales.
- Antes de P-01, el README informaba 51 operaciones. P-01 lo actualiza a las 67
  operaciones del esquema, sin alterar los registros históricos.

Fuentes complementarias: [auditoría conjunta](auditoria-frontend-backend.md),
[cobertura de producto](product-backend-coverage.md), [trazabilidad](traceability.md),
[configuración](../app/core/config.py), [CI backend](../.github/workflows/backend-ci.yml)
y [límites de datos](adr/0001-data-boundary.md).

## 3. Cómo se medirá el 90%

El 55–60% conversado antes era una estimación sobre un alcance mayor con cuentas.
**No se reutiliza como medición de esta versión anónima.** La línea base verificable
se construye en `P-00`; una pantalla o un endpoint aislados no cierran una capacidad.

Propuesta de pesos para congelar antes de implementar:

| Capacidad de la versión anónima | Peso | Tareas principales |
| --- | ---: | --- |
| Onboarding y sesión persistente | 6 | P-02, P-03 |
| Objetivos y tareas | 6 | P-06 |
| Hábitos | 5 | P-06 |
| Agenda y replanificación | 7 | P-07 |
| Foco completo | 11 | P-04, P-05 |
| Captura y envío real de uso | 11 | P-08, P-09 |
| Intervenciones y feedback | 7 | P-10 |
| Preferencias efectivas | 4 | P-03, P-15 |
| Mensajes y sugerencias | 3 | P-14 |
| Pausas registradas | 5 | P-11 |
| Ánimo y energía persistentes | 4 | P-12 |
| Analítica con datos reales | 7 | P-13 |
| Notificaciones locales | 5 | P-15 |
| Privacidad, borrado y exportación | 6 | P-17 |
| Persistencia y recuperación offline | 5 | P-16 |
| ML evaluado e integrado | 8 | ML-01 a ML-08 |
| **Total** | **100** | |

El avance certificado es la suma de pesos de capacidades cuyos criterios completos
estén aprobados. Para seguimiento interno se registran contrato, implementación,
integración y validación, pero esos estados parciales no certifican entrega completa.
La matriz debe enlazar cada criterio con prueba, commit, entorno y fecha.

Para declarar **al menos 90%** se exigen simultáneamente:

- Puntaje certificado de 90 o más, sin cambiar pesos para mejorar el resultado.
- Sesión, foco, captura de uso, intervención, consentimiento/borrado, recuperación
  de escrituras y ML real completamente aprobados.
- `P-18`, `P-19` y `P-20` aprobadas: operación, APK y validación integral son puertas
  de salida, aunque no agreguen puntos por separado.
- Ningún defecto crítico: pérdida de datos, mezcla de perfiles, procesamiento sin
  consentimiento, cifras falsas o bloqueo de un flujo esencial.
- Pendientes no críticos identificados y con peso total máximo 10. Es válido cerrar
  todo el alcance; el 10% no es una cuota que deba dejarse sin hacer.

## 4. Reglas de implementación que deben conservarse

1. Reutilizar los contratos existentes. No rehacer CRUD que ya está implementado.
2. Conservar identidad anónima y propiedad derivada del Bearer. Un 401 no autoriza
   crear silenciosamente otro perfil ni perder la credencial anterior.
3. Mantener nombres/frases/notas privadas locales conforme a los ADR. Los mensajes
   personales son la excepción explícita ya autorizada; no pasan a ser variables ML.
4. Las propuestas nuevas de check-in guardan únicamente números/fecha/zona y requieren
   propósito y elección explícitos. Su nota libre permanece local.
5. Diseñar cambios aditivos y compatibilidad móvil. Cada ampliación persistente lleva
   migración, pruebas PostgreSQL y actualización coordinada de readiness/configuración.
6. Cada PR funcional incluye contrato, backend, adaptación móvil necesaria y evidencia
   correspondiente; si se divide en PRs dependientes, no marcar el flujo cerrado antes
   de integrar todos. Actualizar OpenAPI/Postman y documentos afectados.
7. No usar datos sintéticos para certificar calidad real ni transformar feedback ambiguo
   en una etiqueta de certeza. No introducir texto libre, identificadores de apps o
   variables nuevas al modelo sin revisar/versionar el contrato.

8. Evitar sobreingeniería en backend y frontend: reutilizar las piezas existentes,
   limitar cada cambio al comportamiento de la tarea y no crear capas genéricas
   ni capacidades anticipadas sin una necesidad concreta.

## 5. Tareas de aplicación y backend

P-00 tiene su [contrato de entrega y matriz de aceptación](release-anonima-v1.md)
confirmados tras la fusión del PR #34. P-01 fue confirmada tras fusionar el PR #35;
la [evidencia y comandos](validacion-p01.md) distinguen ejecución local y CI.
P-02 fue confirmada tras fusionar frontend #9 y backend #36.
P-03 fue confirmada tras fusionar backend #37 y frontend #10.
P-04 fue confirmada tras fusionar backend #38 (`a5910f9`), incluida la corrección
de intenciones abiertas `ed97ba1`, con CI aprobado. Su [contrato](focus-contract.md)
y [validación](validacion-p04.md) permanecen como referencia.
P-05 fue confirmada tras fusionar frontend #11 (`425b67d`) y backend #39
(`1b936af`); su [validación](validacion-p05.md) conserva la evidencia de revisión.
P-06 fue confirmada tras fusionar frontend #12 (`cd96663`) y backend #40 (`f1c5be3`).
P-07 fue confirmada tras fusionar ambos PR. P-08 fue fusionada en frontend #14,
con CI aprobado en API 24/33/36. La prueba en Honor 400 Pro (MagicOS 10, Android 16)
confirmó arranque, conexión al backend y agregados locales, pero detectó 422 por
desfase de reloj y cortes al reconciliar el foco. Las correcciones incorporan
regresiones; queda repetir la prueba física con el APK actualizado.
P-09 y posteriores siguen pendientes; aún no se envían esos agregados al servidor.
También faltan el ensayo de 30 minutos, batería y evaluación de ML con datos reales.
Por instrucción del solicitante,
cada tarea se presenta en PR cuando modifica Git y se espera su confirmación antes
de continuar con otra; no se fusionan automáticamente los PRs.
`BE`: backend; `FE`: Flutter/Android; `QA`: validación; `OPS`: despliegue/operación.
Las rutas futuras son contratos propuestos: se fijan en la tarea antes de codificarlos.

Tras confirmar el merge de P-04, el solicitante indicó continuar con P-05.
La dependencia concreta es conectar el temporizador local de Flutter al contrato
de foco ya fusionado: operaciones, recuperación y tareas reales, sin rediseño ni
dependencias nuevas. P-04 no modificó Flutter; P-05 no cambia la lógica backend.
Antes de ampliar frontend fuera de este alcance se explicará la necesidad concreta.

El solicitante autorizó continuar con P-06 tras esos merges. La revisión confirma
que el backend ya ofrece los contratos necesarios. P-06 completa la integración
Flutter de objetivos, tareas y hábitos; conserva los metadatos privados locales
de P-00, sin migraciones ni cambios funcionales backend.

### P-00 — Congelar alcance, criterios y decisiones de datos

**Responsables:** BE + FE + QA. **Dependencias:** ninguna. **Prioridad:** inicio.

- Convertir las 16 capacidades en una matriz de aceptación, con peso, estado actual,
  prueba esperada y evidencia. Separar alcance anónimo de la futura versión con cuentas.
- Resolver semántica de objetivo completo, tarea planificada, pausa realizada,
  tiempo efectivo, zona local y frecuencia de sugerencias.
- Documentar qué metadatos de objetivos necesita el servidor para agenda/reportes y
  cuáles permanecen locales. No enviar títulos por ampliar esos metadatos.
- Fijar almacenamiento numérico optativo de bienestar y retención de módulos nuevos.
- Definir versiones Android soportadas, dispositivos de prueba y objetivos medibles
  de batería, latencia y disponibilidad de captura; no prometer vigilancia instantánea.

**Aceptación:** matriz de release y decisiones concretas listas para revisión;
funciones fuera de alcance identificadas y su retirada del recorrido asignada a
P-02/P-19. La confirmación del solicitante sobre
[anon-v1](release-anonima-v1.md) habilita empezar P-01. P-00 no acredita cambios
de comportamiento de UI, que deben implementarse y validarse en esas tareas.

### P-01 — Reproducir calidad, contratos y migraciones

**Responsables:** BE + QA + OPS. **Dependencias:** P-00.

- Conservar la línea base de 1.695 pruebas locales; ejecutar los 270 casos de integración
  en una base PostgreSQL exclusiva de pruebas, nunca en una base con datos del usuario.
- Comprobar instalación vacía, actualización desde head actual y consistencia Alembic/ORM.
- Revisar disparadores CI: backend actualmente limita pushes a `main` y `dev/facundo`;
  cubrir las ramas de implementación o exigir PR con checks obligatorios.
- Generar inventario OpenAPI y corregir referencias actuales obsoletas de 51 operaciones.
- Mantener las guardas CI de cobertura (hoy 65% líneas/50% ramas), sin confundirlas con
  porcentaje funcional ni sustituir pruebas de invariantes por un número de cobertura.

**Aceptación:** pipeline reproducible verde, migraciones coherentes y evidencia PostgreSQL
con versión/fecha. Cada nueva tarea agrega pruebas de su comportamiento y riesgos reales.

### P-02 — Completar entrada anónima y sesión persistente

**Responsables:** FE; BE para compatibilidad. **Dependencias:** P-00, P-01.

Entrega confirmada tras su fusión: [frontend PR #9](https://github.com/FacundoLazo71/eunora-frontend/pull/9).
La [validación P-02](validacion-p02.md) describe recuperación, rotación, revocación,
adaptación a la estructura actual de Flutter y evidencia; C01 no se certifica por mocks.

- Usar la rama de integración como base revisable; conectar inicio/restauración de sesión
  y almacenamiento seguro antes de enviar el primer POST.
- Implementar estados de red, error y credencial inválida; probar reinstancia de la app,
  respuesta perdida al alta/rotación y restauración sin duplicar perfil.
- Retirar del recorrido de esta versión los formularios/login Google y las promesas de
  respaldo entre dispositivos. Mostrar límites de una sesión anónima de forma clara.
- Conectar rotación/revocación donde se expongan. Explicar la pérdida de acceso antes
  de descartar la única credencial; revocar sesión no equivale a borrar el perfil.

**Aceptación:** tres reinicios y un corte de red conservan el mismo perfil; un 401 no
crea otro automáticamente; no se informa login/respaldo simulado como logrado.

### P-03 — Onboarding, consentimiento y preferencias persistentes

**Responsables:** BE + FE. **Dependencias:** P-02.

Implementación y límites: [validación P-03](validacion-p03.md). Consentimientos
independientes, actualización parcial y guardas de generación/entrega; avisos Android
siguen en P-15 y captura real en P-08/P-09. No certifica C01/C08 sin validación APK.

- Enviar áreas de mejora y frecuencia seleccionadas; eliminar `balanced` fijo.
- Consultar estados de consentimiento del servidor y gestionar procesamiento y entrenamiento
  como elecciones separadas, ambas distintas del permiso Android.
- Extender preferencias solo para controles visibles sin contrato: disparadores,
  apoyo preferido y avisos habilitados. Mantener pausa, zona y quiet hours existentes.
- Establecer precedencia entre frecuencia 4/2/1 (BE-10) y ajustes posteriores de límite diario;
  una actualización no debe sobrescribir otros controles inadvertidamente.

**Aceptación:** preferencias sobreviven al reinicio y gobiernan generación/entrega;
sin consentimiento vigente no se envían métricas ni se habilita entrenamiento.

### P-04 — Completar el contrato backend de foco

**Responsables:** BE. **Dependencias:** P-00, P-01.

Implementación confirmada tras el merge de #38: [contrato de foco](focus-contract.md) y
[evidencia P-04](validacion-p04.md). Conserva compatibilidad con el cierre anterior;
la recuperación completa usa claves y eventos nuevos. Su integración móvil sigue
siendo una tarea separada y C05 no se certifica únicamente por este backend.

- Añadir historial paginado y detalle propio, filtros por rango/estado y búsqueda de
  creación por clave cliente para reconciliar operaciones sin respuesta.
- Añadir eventos idempotentes de pausa/reanudación, bloques de trabajo/descanso,
  finalización/abandono y asociación opcional propia con tareas/agenda.
- Definir fin recuperable: replay idéntico devuelve resultado confirmado; reutilizar
  clave con otro contenido devuelve conflicto. Preservar una única sesión sin finalizar.
- Calcular duración efectiva desde intervalos válidos; no usar `ended_at-started_at`
  como minutos concentrados. Validar orden, concurrencia, timestamps y reloj del cliente.
- Adaptar `_resolve_context` de métricas: ventanas de pausa/descanso no son foco activo;
  manejar cambios de bloque, captura retrasada y ventanas que cruzan fronteras.

**Archivos base:** `app/api/routes/focus.py`, `app/schemas/mvp.py`,
`app/models/entities.py`, `app/services/metrics.py`; extraer servicio de foco si procede.

**Aceptación:** 10 min activos + 5 min de pausa + 10 min activos producen 20 min efectivos;
reintentos/concurrencia no duplican eventos ni crean dos sesiones activas; un perfil
ajeno obtiene el mismo 404. Métricas durante pausas no disparan intervención de foco.

### P-05 — Conectar foco Flutter y recuperación del temporizador

**Responsables:** FE. **Dependencias:** P-02, P-04, protocolo de P-16.

Implementación preparada para revisión en Flutter. [Evidencia y límites](validacion-p05.md):
se reutilizan las pantallas y el almacenamiento existentes; el journal se limita
a foco. El cierre técnico no certifica Android físico ni C05 completo por sí solo.

- Implementar repositorios API de preparación/foco y conectar iniciar, pausar, reanudar,
  completar/abandonar y resultados con las claves estables de operaciones.
- Persistir estado local y reconciliar con sesión remota al abrir/reconectar.
- Derivar el temporizador de tiempo/estado persistidos; no depender del número de ticks.
- Sincronizar tareas del temporizador con `GoalTask` real y reflejar resultados en Inicio.

**Aceptación:** bloquear pantalla, cambiar de app, matar proceso y perder red no inventa
minutos ni pierde el foco; al regresar se recupera un estado consistente y explicable.

### P-06 — Cerrar objetivos, tareas y hábitos ya existentes

**Responsables:** BE + FE. **Dependencias:** P-00, P-02.

Implementación técnica preparada: [alcance, validación y límites P-06](validacion-p06.md).
Reutiliza los PATCH, archivo y consultas existentes. Los resúmenes de hábitos
declaran configuración actual; no se añade un historial de programaciones.

- Alinear finalización explícita de objetivo con progreso de tareas en todas las pantallas;
  usar el PATCH existente y no inferir estados contradictorios en el adaptador.
- Completar edición/archivo, relaciones propias, errores y paginación; conservar texto local.
- Resolver duración/fecha límite/categoría de objetivo según P-00; ampliar solo metadatos
  técnicos necesarios, con migración y validación, si el contrato acordado los requiere.
- Completar frecuencias de hábitos, activar/desactivar, marcar/desmarcar e historia.
- Si un gráfico afirma historial de programación, guardar vigencias de configuración;
  de lo contrario mostrar claramente que se calcula con configuración actual.

**Aceptación:** checks/estados coinciden en Inicio, objetivos, hábitos y foco; reinicio y
replay no duplican realizaciones; editar un horario no reescribe cumplimiento pasado.

### P-07 — Completar agenda, proyecciones y replanificación real

**Responsables:** BE + FE. **Dependencias:** P-06; P-04 para vínculo de foco.

- Presentar actividades, hábitos programados/flexibles, tareas y sin horario desde los
  endpoints actuales, recorriendo páginas por sección y mostrando totales correctos.
- Planificar tareas con `source_kind=goal_task` y `goal_task_id`, no una actividad
  personal con `goalId` únicamente local. Completar tarea en su origen.
- Conectar conflictos, selección movible, preview y apply con confirmación de cambios;
  manejar vencimiento, modificación concurrente y replay del recibo.
- Definir horas inexistentes/ambiguas por cambio horario y fecha local explícita;
  rechazar o resolver casos no soportados con un mensaje claro, sin convertirlos mal.

**Aceptación:** replanificar mueve exactamente lo confirmado; el mismo apply no repite
movimientos; completar tarea desde agenda se refleja en objetivo; fecha/zona coinciden.

### P-08 — Implementar captura Android de uso agregado

**Responsables:** FE/Android. **Dependencias:** P-03, contrato P-04, ML-01.

- Implementar acceso UsageStats y comprobar el permiso real, concesión/revocación,
  disponibilidad y estados bloqueados. Clasificar aplicaciones **en el dispositivo**.
- Versionar la correspondencia local de categorías y conservar `unknown` sin inventar
  clasificación. Excluir usos no observables en vez de reportarlos como cero.
- Formar ventanas deterministas sin doble conteo; tratar pantalla apagada, cambio de
  app/categoría, reloj, reinicio y cambio de contexto/pausa.
- Elegir y probar ejecución en segundo plano compatible con Android soportado;
  documentar frecuencia/latencia real y consumo. No equiparar trabajo diferido con
  detección inmediata continua.
- No transmitir `package_name`, eventos crudos ni contenido de notificaciones.

**Aceptación:** una secuencia controlada de apps produce categorías y duraciones
agregadas verificables; revocar permiso o consentimiento detiene captura/envío.
Probar en al menos un dispositivo físico y el conjunto de versiones fijado en P-00.

### P-09 — Enviar métricas con contexto y reconciliación

**Responsables:** BE + FE. **Dependencias:** P-04, P-08, P-16.

- Persistir UUID y payload antes del envío; reutilizarlos en reintentos y respetar
  cuotas, `Retry-After`, límites temporales y conflictos 409.
- Asociar cada ventana a foco/intención técnica válida. Dividir al cambiar contexto,
  categoría, bloque o estado; no usar `GuidingIntention` como sustituto.
- Ajustar frecuencia al límite actual de 240 escrituras por perfil/hora o revisar
  cuota con mediciones. No enviar una solicitud por segundo.
- Reconciliar cola y resultados; las métricas antiguas conservan detección pero no
  crean intervenciones actuales. Distinguir retraso, falta de cobertura y fallo.

**Aceptación:** enviar dos veces la misma ventana crea una métrica; reutilizar UUID con
cambios da 409; un lote acumulado offline no genera una ráfaga de avisos antiguos.

### P-10 — Completar intervenciones, respuestas y feedback

**Responsables:** BE + FE. **Dependencias:** P-03, P-05, P-09.

- Presentar intervenciones reales y mapear sin pérdidas `pending`, `accepted`,
  `postponed`, `dismissed`, `rejected`, `intentional_use`.
- Conectar posponer, descartar, uso intencional e historia/feedback con UUID estable;
  respetar estados finales y fecha habilitada de respuesta.
- Separar intervención aceptada de ejercicio iniciado/completado, enlazando la pausa
  correspondiente cuando se implemente P-11. No crear un falso estado remoto `completed`.
- Mostrar explicación fiel a señales utilizadas y versión de estrategia; no inventar
  una explicación individual a partir de importancias globales del modelo.

**Aceptación:** cada acción queda registrada una vez y reaparece igual tras reinicio;
la corrección del usuario se conserva para ML sin modificar automáticamente el detector.

### P-11 — Catálogo y ejecución persistente de pausas

**Responsables:** BE + FE. **Dependencias:** P-04, P-10.

- Alinear los diez tipos Flutter y sus duraciones/IDs; conservar compatibilidad o
  correspondencia explícita con los dos ejercicios actuales.
- Crear recursos de ejecución: inicio, fin/abandono, duración efectiva, resultado
  estructurado opcional y referencias propias a intervención/foco.
- Incorporar claves idempotentes, consulta/historia paginada y recuperación de fin.
- Mantener notas de reflexión/descarga mental locales y separadas del resultado numérico.

**Aceptación:** aceptar una intervención no aumenta pausas completadas; ejecutar y
terminar una pausa sí lo hace una sola vez, incluso si se pierde la respuesta.

### P-12 — Persistir ánimo y energía

Implementación y evidencia: [contrato](wellbeing-contract.md) y
[validación P-12](validacion-p12.md). PRs dependientes dirigidos a `main`, sin merge
automático. La exportación y limpieza de bienestar no cierran el ciclo integral P-17.

**Responsables:** BE + FE. **Dependencias:** P-00, P-03, P-17 para ciclo de datos.

- Propuesta: contrato de check-in con UUID cliente, instante, zona y valores estrictos
  1–5, sin nota libre. Definir propósito, elección y retención antes de habilitar envío.
- Crear/listar por rango/consultar/eliminar según contrato; aislamiento, paginación,
  idempotencia y borrado en cascada. No inferir un estado emocional desde uso del teléfono.
- Sustituir el store solo en memoria por persistencia; si la persona elige mantener
  bienestar local, conservarlo localmente y combinarlo allí con analítica remota.

**Aceptación:** reiniciar no pierde registros; rechazar envío permite persistencia local;
exportación y borrado alcanzan todos los registros autorizados y la nota sigue local.

### P-13 — Analítica real e históricos

Implementación: [contrato](analytics-contract.md), [evidencia y límites](validacion-p13.md).
P-12 fue confirmada tras fusionar backend #46 y frontend #19. P-13 conserva
el resumen UTC anterior y no reconstruye estados pasados desde fotografías actuales.

**Responsables:** BE + FE. **Dependencias:** P-04, P-06, P-09, P-11, P-12.

- Diseñar consultas por rango y zona: uso por categoría/día/hora, foco efectivo,
  pausas, intervenciones, hábitos y objetivos. Acotar rangos y añadir índices necesarios.
- Mantener compatibilidad con `/summaries/weekly`; diferenciar ventana móvil UTC,
  semana local y periodo comparativo equivalente.
- Agregar cada fuente con su semántica; no sumar dos veces ventanas de uso concurrentes
  ni atribuir todo un intervalo al día equivocado cuando cruza medianoche.
- Añadir eventos/historia si se requiere una serie de tareas completadas/reabiertas:
  la fotografía actual de tareas no reconstruye por sí sola ese historial.
- Sustituir cifras fijas del perfil y gráficos demo; mostrar cobertura, ausencia de
  datos y muestras insuficientes. Relaciones de bienestar son descriptivas.

**Aceptación:** un conjunto controlado de registros produce totales esperados en API
y pantallas; las etiquetas «hoy/semana» usan sus fechas reales y zona elegida.

### P-14 — Mensajes personales y sugerencias con fundamento

Implementación: [contrato contextual](support-context-contract.md),
[validación y límites](validacion-p14.md). P-13 fue confirmada después de fusionar
backend #47 y frontend #20. Se mantiene la separación entre texto personal, reglas
explicables y cualquier resultado ML; no se añade un LLM ni una nueva migración.

**Responsables:** BE + FE. **Dependencias:** P-03, P-06, P-10, P-13.

- Seleccionar mensajes activos según `start`, `intention_deviation`, `intervention`,
  relaciones y preferencias. Definir prioridad, repetición y condiciones sin coincidencias.
- Presentarlos en el momento correspondiente y conservar edición/archivo completos.
- Para recomendaciones de bloque/pausa, empezar con reglas explícitas basadas en datos
  disponibles; devolver motivo, origen y falta de evidencia cuando corresponda.
- Separar mensajes de usuario, sugerencias por reglas y resultado ML. No presentar
  una recomendación fija como aprendizaje personalizado ni añadir un LLM a este alcance.

**Aceptación:** un mensaje inactivo o de otro contexto no aparece; las sugerencias
explican su fundamento y no inventan patrones cuando faltan registros.

### P-15 — Recordatorios locales y controles efectivos

**Responsables:** FE/Android; BE para preferencias compartidas. **Dependencias:** P-03,
P-05, P-07, P-10, P-11.

Implementación y condiciones soportadas: [contrato y validación P-15](validacion-p15.md).
Reutiliza preferencias, agenda, foco, intervenciones y consentimiento existentes;
no añade endpoints, tablas, migraciones ni push. CI del nuevo SHA y compatibilidad
física siguen pendientes hasta su verificación; no se certifica C08/C13 ni el 90%.

- Implementar permisos/canales y avisos locales de agenda, hábitos, foco y posposición;
  agregar otros disparadores solo si están habilitados por el contrato de preferencias.
- **Aviso emergente de intervención (heads-up), implementado en PR frontend #23;
  validación nativa pendiente.** Configurar en FE/Android
  el banner superior mientras se usa otra app: importancia alta para el canal de
  intervenciones y prioridad equivalente en Android anterior a API 26. Contemplar
  instalaciones con el canal ya creado, ofreciendo acceso a sus ajustes sin borrar
  ni eludir elecciones del usuario. Mantener consentimiento, permiso, silencio,
  pausa, cuotas y deduplicación; sin overlays, pantalla completa ni nuevos endpoints.
  Validar configuración y entrega con pruebas automatizadas/emuladores; la apariencia
  final depende de Android y sus ajustes. Compatibilidad física en la ronda acordada.
- Reprogramar/cancelar al editar, completar, revocar o borrar; recuperar tras reinicio
  y cambio de zona, respetando quiet hours y deduplicación.
- Definir entrega de intervenciones recibidas en sincronización y su latencia soportada;
  sin push no prometer entrega inmediata si Android no permite ejecutar la app.
- Aplicar No molestar solo con soporte/permiso real; si no es viable en esta versión,
  limitarlo explícitamente y retirar el interruptor simulado del flujo habilitado.

**Aceptación:** un aviso programado aparece una vez en condiciones soportadas; editar o
borrar lo cancela; denegar permiso deja operativas las funciones básicas sin falsos avisos.
El aviso emergente requiere aprobar la validación de canales nuevos y existentes
del PR #23; no se considera cubierto por las pruebas anteriores en el Honor.

### P-16 — Cola durable, reintentos y reconciliación móvil

**Responsables:** BE + FE. **Dependencias:** P-00, P-02. Ejecutar temprano.

Implementación y límites de reintento: [P-16](p16-sync.md). La cola de producto
complementa los journals existentes; no habilita envíos con Flutter cerrado.

- Persistir operaciones con ID estable, payload, propietario, dependencias, orden y
  estado; distinguir pendiente/enviado/confirmado/conflicto sin mostrar éxito falso.
- Inventariar garantías por endpoint. No reintentar ciegamente un POST no idempotente:
  mensajes personales hoy crean una fila nueva por POST; ampliar con clave cliente
  y migración compatible. Revisar también eventos de consentimiento y nuevos recursos.
- Para PATCH/DELETE definir precondiciones/replay y resolución de edición concurrente;
  no convertir automáticamente cualquier 404/409 en éxito.
- Ordenar entidades padre/hijas; reconciliar IDs temporales/remotos y etiquetas locales.
- Tratar 401/403/409/422/429/5xx, backoff y pérdida de respuesta; nunca reenviar datos
  pendientes de otro perfil ni reactivar una cola revocada.
- Protocolo de borrado debe conservar el mínimo estado necesario para reconciliar
  una respuesta perdida, sin reconstruir el perfil eliminado.

**Aceptación:** cerrar app sin red y reabrir/reconectar completa operaciones una vez;
creaciones de mensajes no se duplican; revocación/borrado impide futuros envíos.

### P-17 — Borrado integral, exportación y retención

**Responsables:** BE + FE + OPS. **Dependencias:** P-00, P-02; contrato temprano.

- Conectar `DELETE /profiles/me` y su recibo; definir resultado visible si se pierde
  respuesta tras borrado. Eliminar credencial, texto, cachés, cola y avisos del perfil.
- Extender cascadas/limpieza a foco/eventos, pausas, check-ins, etiquetas ML y cualquier
  tabla nueva. Separar borrado total, revocación de consentimiento y revocación de sesión.
- Implementar exportación autenticada de datos propios, versionada y consistente;
  Flutter agrega sus textos locales cuando la persona los incluye. No reutilizar el
  exportador de candidatos de entrenamiento como exportación personal.
- Fijar retención de métricas, nuevos registros, bundles de entrenamiento y backups,
  y ejecutar limpieza con pruebas. Documentar tratamiento de modelos ya entrenados:
  revocar no equivale a eliminar automáticamente su influencia estadística.
- Conservar procedencia privada para excluir/borrar muestras y decidir retirada/reentrenamiento;
  restaurar un backup no debe reactivar envíos ni reintroducir datos borrados sin control.

**Aceptación:** tras borrar, el token no autentica y no quedan recursos propios ni
envíos/avisos locales; una exportación no contiene datos ajenos ni secretos de operación.

### P-18 — Operación, rendimiento y recuperación de backend

**Responsables:** BE + OPS + QA. **Dependencias:** P-01; completar tras ampliaciones.

- Preparar staging HTTPS con base persistente y migraciones automatizadas, secretos
  fuera del repo, imagen runtime y readiness coherente. Probar configuración de producción.
- Verificar que rate limiting esté habilitado donde corresponda: `APP_ENV=production`
  no sustituye por sí solo la activación de todas las protecciones operativas.
- Añadir observabilidad agregada de cola, captura, decisiones, abstenciones y fallos ML,
  sin labels de perfil ni payloads privados. Conectar alertas a un destino operativo.
- Medir consultas/índices, serialización por perfil y latencias con inferencia; evitar
  bloquear el event loop con cómputo costoso bajo concurrencia representativa.
- Ensayar backup/restauración en base separada, rollback de aplicación/modelo compatible,
  retención y actuación ante pérdida de base/modelo. Registrar tiempos recuperables.

**Aceptación:** staging supera objetivos fijados en P-00, alerta ante fallos y puede
restaurarse sin pérdida/duplicación indebida; no se toma configuración local como evidencia.

### P-19 — APK de entrega y CI Flutter en modo API

**Responsables:** FE/Android + OPS. **Dependencias:** P-02, P-18.

- Añadir `INTERNET` al manifiesto principal; revisar permisos reales de cada función.
- Crear configuración de release/staging con `EUNORA_DATA_MODE=api` y URL HTTPS
  alcanzable desde el teléfono; impedir que una compilación de entrega use demo por defecto.
- Configurar identificador/firma/versionado y gestión privada de claves.
- Ejecutar formato, analyze, tests y build API en CI; conservar APK y resultados
  descargables para QA, sin publicar automáticamente en una tienda.
- Revisar vacíos, accesibilidad básica, tamaños compactos y mensajes de error en los
  flujos implementados; no dejar botones de éxito simulado ni estadísticas de ejemplo.

**Aceptación:** APK instalable conecta al staging, conserva sesión y ejecuta los flujos
sin localhost, modo demo ni claves de firma en el repositorio.

### P-20 — Validación integral y cierre medible de release

**Responsables:** QA + BE + FE + OPS. **Dependencias:** tareas del alcance, ML-07, ML-08.

- Ejecutar recorridos de la sección 8 en APK API y PostgreSQL real; conservar resultados,
  versión Android/dispositivo, commits, modelo/dataset y fecha.
- Corregir fallos y repetir solo casos afectados y regresiones relevantes.
- Completar matriz de puntaje, defectos y pendientes; vincular evidencia por capacidad.
- Revisar compatibilidad entre versión móvil/API/esquema/modelo y documentar rollback.

**Aceptación:** al menos 90 puntos certificados, todas las puertas críticas aprobadas
y ningún fallo crítico abierto. Si ML-07 no puede cerrarse por falta de datos/calidad,
informar «implementación técnica lista; ML real pendiente», sin declarar logrado ese hito.

## 6. Plan específico de machine learning

### Diagnóstico actual

| Pieza | Existe | Falta |
| --- | --- | --- |
| [Variables y etiquetas](../app/ml/dataset.py) | 16 variables controladas; validación, contexto y exclusiones | Validación semántica de etiquetas y población de aplicación |
| [Entrenamiento](../app/ml/training.py) | RF, regresión logística, holdout y CV por propietario; métricas/importancias | CLI de entrenamiento desde bundle, selección solo en entrenamiento, criterios de release |
| [Extracción](../app/services/training_dataset.py) y [exportación](../scripts/export_training_dataset.py) | Snapshots, consentimiento al crear/extraer, HMAC, JSONL, manifest y hash | Datos reales, muestreo no limitado a intervenciones y trazabilidad de revocación externa |
| [Artefacto](../app/ml/artifact.py) | Hash esperado, versiones, contrato y validación estricta del pipeline | Productor de artefacto de release, registro/promoción y montaje en despliegue |
| [Inferencia](../app/services/random_forest.py) | `predict_proba`, umbral, validación de resultados | Modelo real evaluado, medición operativa y promoción controlada |
| [Seguridad de decisión](../app/services/detection.py) | Fallo en inferencia → abstención sin intervención | Modo de evaluación sin intervención, rollback probado y observabilidad ML |

Hallazgos que condicionan las tareas:

- `derive_label` toma aceptación/«útil» como positivo y uso intencional/«incorrecto»/
  falso positivo como negativo. **Aceptar una sugerencia no demuestra por sí solo
  divergencia.** Son señales indirectas; deben validarse antes de tratarse como verdad.
- El extractor excluye métricas sin intervención. Por inspección, inferimos sesgo de
  selección: esas muestras no permiten acreditar rendimiento sobre todas las ventanas
  ni medir los falsos negativos del detector previo.
- `TrainingConfig` fija umbral **0,5** y RF oficial; la regresión puede superar RF y
  solo producir una advertencia. No hay criterio automático de aprobación de calidad.
- El mínimo técnico del manifiesto es **6 grupos por clase** con configuración actual;
  no prueba representatividad ni garantiza que exista una partición válida.
- El cargador exige tipos exactos de pipeline/preprocesador/RF. Agregar calibración
  como wrapper no sería compatible sin nueva versión del contrato y sus validaciones.
- `SafeDetectionStrategy` abstiene si falla una predicción. Un artefacto inválido al
  arranque **hace fallar el inicio**; hoy no hay cambio automático a reglas.
- No se encontró en el código de aplicación un comando que convierta un bundle en
  modelo desplegable; `joblib.dump` aparece en fixtures de pruebas.

### ML-01 — Definir objetivo, etiquetas y criterios de evaluación

**Responsables:** BE/ML + producto/QA. **Dependencias:** P-00. Iniciar pronto.

- Definir si se estima divergencia declarada, utilidad de sugerencia u otro objetivo;
  alinear nombre del target, textos de UI y etiquetado. No mezclar objetivos distintos.
- Fijar población: categorías/contextos/ventanas donde se permite inferir y abstener.
- Diseñar señal explícita y voluntaria de uso alineado/no alineado, sin inducirla con
  la predicción del modelo. Mantener señales indirectas separadas y registrar procedencia.
- Definir qué se conserva de v1; si cambia significado del target, variables, contexto
  de foco o etiquetas, versionar dataset/feature/artifact sin reinterpretar snapshots viejos.
- Congelar criterios del piloto antes de observar test final. Propuesta inicial para
  discusión con datos: precisión positiva >=0,80 y recall >=0,70 en test independiente,
  intervalo de confianza y cobertura reportados, y ausencia de regresión inaceptable
  frente a reglas. Son **metas de producto propuestas**, no eficacia demostrada.
- Fijar también presupuesto de falsos avisos por usuario/día y latencia p95 con P-00;
  no usar accuracy global como única puerta de salida.

**Aceptación:** contrato de target/etiquetas/población y criterios numéricos versionados;
no queda «modelo listo» definido solo como que `predict_proba` devuelve un número.

### ML-02 — Construir el dataset y el protocolo de recolección

**Responsables:** BE/ML + FE. **Dependencias:** ML-01, P-03, P-08, P-09, P-10, P-17.

- Mantener dataset sintético pequeño para pruebas de mecánica y casos límite, marcado
  como sintético en manifest/reporte/modelo; separar físicamente del dataset real.
- Implementar etiquetado opcional en ventanas con y sin intervención para observar
  negativos reales y posibles falsos negativos, con frecuencia limitada y abstención.
- Extender almacenamiento/extracción con procedencia, versión y consentimiento vigente;
  no derivar etiqueta de la categoría observada o del score del detector.
- Versionar JSONL/manifiesto con hash, fecha de corte, distribuciones, exclusiones,
  alcance de población y agrupación por propietario; validar contenido al importar.
- Definir con el piloto el tamaño requerido para precisión/recall y sus intervalos,
  cubriendo ambas clases y usuarios/contextos distintos. Rechazar datasets insuficientes;
  no declarar suficiente un número arbitrario de filas repetidas de un solo usuario.
- Conservar registro privado para gestionar revocación/borrado de bundles sin enviar
  identificadores directos al entrenamiento ni dejar datos reales en Git.

**Aceptación:** exportador/importador verifican hash/esquema y rechazan muestras sin
consentimiento, incompatibles o ambiguas; un dataset real es distinguible de uno sintético.

### ML-03 — CLI reproducible de entrenamiento y evaluación

**Responsables:** BE/ML. **Dependencias:** ML-01; formato ML-02.

- Añadir comando offline, por ejemplo `python -m scripts.train_detection_model`, que
  lea bundle/manifiesto, valide tipos/versiones/hash y construya `GroupedTrainingSample`.
- Reutilizar el entrenamiento actual; fijar semilla, versiones y configuración de cada
  corrida. Fallar con diagnóstico agregado si no hay particiones válidas.
- Producir reporte JSON/Markdown con distribución, grupos/particiones, configuración,
  métricas, matriz de confusión, importancias y advertencias; sin filas/IDs privados.
- Publicar resultados de forma atómica y sin sobrescribir silenciosamente una corrida.
- Incluir un smoke sintético de exportar → entrenar → cargar → inferir en CI.

**Aceptación:** mismo bundle/configuración/entorno reproduce resultados equivalentes;
el comando crea salidas completas o no publica ninguna. Nunca entrena en cada request.

### ML-04 — Evaluación independiente y umbral

**Responsables:** BE/ML + QA. **Dependencias:** ML-03.

- Preservar separación por propietario y preprocesamiento ajustado solo en training;
  añadir evaluación temporal si el caso exige generalización futura.
- Comparar RF con regresión logística, reglas actuales y baseline trivial. Reportar
  precision/recall/F1 por clase, ROC-AUC/PR-AUC, soporte, abstenciones y cobertura.
- Explorar hiperparámetros/umbral únicamente dentro de entrenamiento/CV. Para cambiar
  el umbral fijo 0,5, ampliar `TrainingConfig`, reportes y pruebas; congelar antes del test.
- Evaluar calibración si se comunica el score como probabilidad; si se agrega calibrador,
  usar datos separados por grupo y adaptar artefacto/cargador. Alternativamente mantener
  score experimental claramente identificado hasta disponer de validación suficiente.
- Informar intervalos de incertidumbre agrupados por usuario y análisis por categoría,
  contexto y cobertura; no elegir el modelo mirando repetidamente el test final.
- Generar estado aprobado/rechazado por criterios. No promover RF por ser «oficial»
  si falla; revisar datos/modelo en entrenamiento y reservar una evaluación independiente.

**Aceptación:** reporte independiente reproducible; un modelo que no cumple queda
rechazado aunque las pruebas unitarias pasen. No se exige ni promete «90% accuracy».

### ML-05 — Empaquetado, registro y despliegue del artefacto

**Responsables:** BE/ML + OPS. **Dependencias:** ML-03, ML-04.

- Crear productor de `ModelArtifact` con pipeline entrenado, metadatos, umbral y versión
  compatibles; cargarlo con el mismo validador que usará la API antes de publicarlo.
- Guardar hash, dataset/reporte de origen, dependencias, alcance, estado de aprobación
  y limitaciones en un registro de release; separar el registro del pickle ejecutable.
- Restringir origen de artefacto/hash a operadores y almacenamiento confiable; no
  admitir uploads públicos de modelos ni rutas controladas por peticiones de usuarios.
- Montar modelo de solo lectura en el despliegue y configurar ruta/hash/versiones.
  El Compose actual no aporta ese montaje de modelo.
- Probar promoción y rollback al modelo anterior o a reglas mediante configuración y
  reinicio/despliegue controlado. No confundir eso con fallback automático ya implementado.

**Aceptación:** candidato compatible arranca; hash/taxonomía/features incompatibles se
rechazan; API conserva versión real en detecciones; rollback está documentado y probado.

### ML-06 — Evaluación sin intervención y observabilidad

**Responsables:** BE/ML + FE + OPS. **Dependencias:** ML-05, P-09, P-10, P-18.

- Implementar modo de evaluación: reglas siguen decidiendo y RF produce una predicción
  separada que no genera avisos ni modifica `strategy_name` de la decisión oficial.
- Diseñar persistencia mínima de comparación, versión y latencia, bajo propósito/
  consentimiento correspondiente y política P-17. No duplicar contenido privado en logs.
- Medir fallos, abstenciones, distribución de entradas/scores, cobertura y discrepancias;
  comparar utilidad solo en casos con feedback y declarar el sesgo de esa observación.
- Probar timeout/error/corrupción, regresión de latencia y continuidad de funciones
  básicas. Mantener ausencia de intervención ante fallo del evaluador activo.

**Aceptación:** una caída de RF en modo evaluación no cambia las intervenciones de reglas;
los resultados de ambas estrategias son distinguibles y el registro permite auditarlas.

### ML-07 — Recolectar datos reales, evaluar y habilitar el modelo

**Responsables:** BE/ML + FE + QA + participantes del piloto. **Dependencias:** ML-02,
ML-04, ML-06 y APK operativo. **Dependencia externa actual:** participantes/dataset real.

- Ejecutar piloto consentido con controles de retiro, diversidad de contextos y etiquetas
  independientes. Documentar cobertura y fallos de captura, no solo respuestas positivas.
- Entrenar con training; reservar test por usuarios/tiempo según protocolo congelado.
- Comprobar criterios ML-01, errores por contexto, aceptación de explicaciones y presupuesto
  de avisos. Si no cumple o la muestra no permite concluir, prolongar datos/revisión.
- Promover versión aprobada primero al entorno/población de prueba; verificar resultados
  reales y rollback antes de activar intervenciones generales del modelo.

**Aceptación:** dataset, evaluación y piloto reales respaldan la versión exacta activada.
Sin esto puede cerrarse implementación técnica, pero no «ML listo para uso real».

### ML-08 — Reentrenamiento y mantenimiento

**Responsables:** BE/ML + OPS. **Dependencias:** ML-02, ML-05, ML-06; aplicar en ML-07.

- Incorporar feedback consentido a futuras corridas offline, sin entrenar automáticamente
  al aceptar/descartar una intervención ni adaptar con un único evento.
- Definir disparadores de revisión: deriva de categorías/captura, errores, falsos avisos,
  versión de variables, consentimiento y tamaño del nuevo dataset.
- Comparar nuevo modelo con vigente sobre evaluación reservada; registrar aprobación,
  limitaciones, retirada y rollback. No reutilizar indefinidamente un test ya consultado.
- Aplicar revocación/retención a datasets exportados y registrar decisiones de retirada
  o reentrenamiento cuando corresponda; no prometer desentrenamiento instantáneo.

**Aceptación:** se puede reconstruir qué datos/versiones originaron un modelo y ejecutar
una nueva corrida o retirada controlada sin alterar silenciosamente la versión activa.

## 7. Orden de ejecución y dependencias

| Entrega | Tareas | Salida comprobable |
| --- | --- | --- |
| A. Base y contratos | P-00, P-01; diseñar P-16/P-17 y ML-01 | Alcance anónimo, matriz, semántica de foco/datos y pipeline backend verificado |
| B. Sesión, persistencia y planificación | P-02, P-03, P-06, P-07, P-16 | App API persistente con planificación coherente; sin cuentas demo habilitadas |
| C. Foco completo | P-04, P-05 | Eventos/tiempo efectivo, recuperación y tareas conectadas |
| D. Captura e intervención | P-08, P-09, P-10; P-15 básico | Uso real → contexto → métrica → decisión → respuesta, sin duplicados |
| E. Pausas, bienestar y datos de producto | P-11, P-12, P-13, P-14; completar P-15/P-17 | Históricos, gráficos y mensajes con fuentes reales; privacidad integral |
| F. ML técnico | ML-02 a ML-06; ML-08 | Dataset/CLI/reporte/artefacto, prueba sintética y evaluación sin intervención |
| G. ML real y entrega | ML-07; completar P-18, P-19, P-20 | Piloto/evaluación aprobados, APK y puntaje certificado >=90 |

El protocolo de P-16/P-17 se diseña en A, aunque su implementación se complete por
módulo. P-12 depende de ese contrato de ciclo de datos; P-17 no depende de P-12 para
definirlo, evitando una dependencia circular.

ML-03/04/05 pueden avanzar con fixtures mientras se construye captura. Eso no elimina
la dependencia de ML-07 respecto a datos reales. P-18 y P-19 se preparan desde A/B;
la recolección puede empezar al completar D y el protocolo ML-02, sin esperar todas
las pantallas analíticas. La duración del piloto depende de datos/participación, no
se puede garantizar solo mediante horas de programación.

Camino crítico: **contrato de foco/consentimiento → foco y captura Android → métricas
y etiquetas → dataset real → evaluación ML → habilitación → validación integral**.

## 8. Recorridos de aceptación de release

Cada caso tiene datos de entrada y resultados esperados definidos en P-00. Estos
recorridos no sustituyen los casos PostgreSQL de integridad/concurrencia.

| Caso | Recorrido que debe pasar |
| --- | --- |
| E-01 | Comenzar anónimo, perder respuesta, reabrir: mismo perfil y credencial válida |
| E-02 | Elegir áreas/frecuencia, reiniciar: opciones persistidas y efectivas |
| E-03 | Denegar/revocar permiso Android o consentimiento: no hay captura/envío indebido |
| E-04 | Crear objetivo/tareas/hábito, completar/reabrir/archivar: estados coherentes |
| E-05 | Planificar tarea, ver proyecciones de hábito y completar desde agenda: origen actualizado |
| E-06 | Confirmar replanificación y repetir apply; usar preview vencido: resultado correcto |
| E-07 | Foco con pausas/descansos, cambio de app y reinicio: tiempo efectivo correcto |
| E-08 | UsageStats controlado: duración/categoría verificables, `unknown` y falta de permiso visibles |
| E-09 | Cola offline, proceso cerrado y reconexión: operaciones únicas y ordenadas |
| E-10 | Ventana duplicada/superpuesta/sin contexto/antigua: respuesta y ausencia de aviso indebido |
| E-11 | Intervenir, posponer, uso intencional y feedback: estados/historia correctos |
| E-12 | Aceptar y ejecutar una pausa: aceptación y realización se cuentan por separado |
| E-13 | Registrar bienestar y nota local, reiniciar/exportar/borrar: datos respetan elección |
| E-14 | Comparar estadísticas con registros controlados en zona local y medianoche/DST |
| E-15 | Mensaje contextual activo/inactivo y aviso local editado/borrado: entrega correcta |
| E-16 | Exportar datos propios y borrar perfil con respuesta perdida: no hay reenvíos ni acceso residual |
| E-17 | Dos perfiles y operaciones concurrentes: ninguna lectura/escritura cruza propietario |
| E-18 | Bundle sintético → entrenamiento → artefacto → API: mecánica completa identificada como sintética |
| E-19 | Modelo/hash/versiones inválidos y fallo de inferencia: comportamiento de arranque/abstención probado |
| E-20 | Piloto y test reales cumplen ML-01; versión promovida coincide con reporte y permite rollback |
| E-21 | APK release/API, PostgreSQL migrado, staging HTTPS, restauración y alertas: operación comprobada |

Por cada tarea BE: validación, propietario, idempotencia, concurrencia, cascadas y
migración donde corresponda. Por cada tarea FE: estados vacío/carga/error, reinicio,
permisos y reconciliación. La suite local aprobada hoy no reemplaza estos recorridos.

## 9. Pendientes fuera de esta primera versión

- Correo/contraseña, Google, recuperación de credencial anónima por cuenta y uso en otro equipo.
- Backup/sincronización de texto privado entre dispositivos: requiere diseño específico.
- Integración con calendarios externos y transporte push, salvo ampliación de alcance.
- Optimización global de agenda, IA generativa y modelos adicionales sin necesidad demostrada.
- Añadir hábitos, objetivos o frases privadas como variables ML. No son requisito para
  completar el modelo actual; si se propone contexto adicional, crear un contrato/versionado
  y relacionarlo con BE-S20/BE-S21 sin afirmar que esas tareas históricas quedaron cerradas.

La UI de esta versión no debe prometer estas capacidades. Quedan registradas como
alcance posterior y no se retiran del denominador después de iniciar la medición.

## 10. Referencias técnicas contrastadas

- Android requiere comprobar acceso real a estadísticas de uso:
  [UsageStatsManager](https://developer.android.com/reference/android/app/usage/UsageStatsManager).
- La evaluación debe respetar grupos y separación de entrenamiento/test:
  [validación cruzada de scikit-learn](https://scikit-learn.org/stable/modules/cross_validation.html).
- La interpretación probabilística requiere evaluar calibración y separar los datos
  usados para ajustarla: [calibración de scikit-learn](https://scikit-learn.org/stable/modules/calibration.html).

Primer trabajo al iniciar implementación: **P-00 y P-01**, seguido del contrato **P-04**
y el protocolo **ML-01**, mientras se prepara la base móvil **P-02/P-16**. Este documento
no activa ML, no cambia contratos y no modifica el comportamiento de la aplicación.
