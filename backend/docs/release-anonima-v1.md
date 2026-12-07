# P-00 — Contrato de entrega anónima v1

Fecha: **6 de noviembre de 2026**. Versión de alcance: **anon-v1**.
Estado: **confirmado por el solicitante tras la fusión del PR #34**.

Esta es la primera entrega del [plan de implementación](plan-90-aplicacion-y-ml.md).
Fija decisiones y resultados verificables antes de cambiar comportamiento. Aprobar
este documento autoriza usarlo como referencia de implementación; no acredita que
la aplicación haya superado los criterios ni habilita automáticamente ML.

## Alcance y forma de trabajo

La primera versión utiliza sesión anónima, conforme a la elección del solicitante.
Incluye las 16 capacidades de la matriz siguiente. Correo/Google, recuperación de
credencial por cuenta, respaldo entre dispositivos, calendario externo y push no
forman parte de esta versión. Logros/insignias se postergan conforme a R-05; el estilo
de sugerencias sí se incluye en preferencias. No se modifica el catálogo histórico.

Cada tarea P-* o ML-* se entrega en un PR revisable cuando modifica el repositorio.
Se indican alcance, validación, limitaciones y dependencia de otros PRs. Se espera
confirmación del solicitante antes de empezar la tarea siguiente. No se fusionan
PRs ni se habilita auto-merge como parte de la preparación de la entrega.

P-00 entrega este contrato, decisiones y matriz. La retirada efectiva de botones de
cuentas o promesas demo pertenece a P-02/P-19 y se verifica en sus recorridos; no se
declara realizada por publicar documentación.

## Medición y evidencia

Se congelan los pesos del plan: **100 puntos**. Una capacidad suma su peso completo
solo si pasan **sus tres criterios** y se adjunta evidencia de la versión final.
Código, mocks, pruebas unitarias y navegación local se registran como avance técnico,
pero no certifican por sí solos el recorrido Android/API/PostgreSQL.

Estados de cada criterio: `pendiente`, `aprobado`, `fallido`, `bloqueado`. Los cambios
de estado registran commit backend/frontend, versión APK, modelo cuando corresponda,
entorno, dispositivo, fecha, comando o pasos, resultado y enlace al informe. Datos de
participantes y credenciales no se incluyen en informes públicos ni en Git.

No existe aún una medición integral de anon-v1. Los 16 grupos quedan **pendientes de
certificación**: no equivale a 0% de código implementado ni sustituye la estimación
anterior. No se anuncia un nuevo porcentaje hasta disponer de la evidencia exigida.

Para aprobar la release: >=90 puntos, capacidades críticas C01/C05/C06/C07/C14/C15/C16
aprobadas, puertas G01–G04 aprobadas y ningún defecto crítico. Los pendientes restantes
deben ser no críticos, sumar <=10 puntos y quedar visibles como no disponibles.
Los pesos/criterios no se reducen después de comenzar para alcanzar el porcentaje.

## Matriz de aceptación congelada

Cada fila declara tres criterios separables. Los códigos `Cxx-*` son controles de
esta release; no son criterios nuevos atribuidos al Anexo 3. Todos están pendientes.
Los recorridos E-* remiten a la sección 8 del plan y se ejecutan en P-20, además de
las validaciones propias de cada tarea.

| ID / capacidad / peso | Criterios obligatorios | Evidencia existente y brecha | Cierre y recorridos |
| --- | --- | --- | --- |
| C01 · Sesión y onboarding · **6** | C01-A: alta anónima con respuesta perdida y replay conserva un único perfil. C01-B: credencial y perfil sobreviven tres reinicios; 401 no crea identidad nueva. C01-C: áreas/frecuencia elegidas persisten y no se muestra cuenta/respaldo simulado disponible. | Sesiones e intención personal tienen backend/pruebas locales; integración Flutter parcial. Falta evidencia APK. | P-02/P-03; E-01/E-02. **Crítica**. |
| C02 · Objetivos/tareas · **6** | C02-A: crear, editar, completar/reabrir y archivar conserva estado al reiniciar. C02-B: 100% de tareas no completa objetivo sin acción explícita; todas las pantallas coinciden. C02-C: checks desde foco/agenda actualizan la tarea propia y el progreso una vez. | [Contrato existente](goals.md), pruebas `test_goals.py` e integración; adaptador aún deriva completitud distinta. | P-06; E-04/E-05/E-07. |
| C03 · Hábitos · **5** | C03-A: daily/specific_days/times_per_week respetan fecha/zona/objetivo propio. C03-B: marcar/desmarcar/reintentar/activar/archivar produce el cumplimiento esperado sin duplicados. C03-C: historia y resumen sobreviven reinicio y declaran configuración actual sin inventar vigencias pasadas. | [Hábitos](habits.md) y pruebas locales/PG existentes; falta validar recorrido Android. | P-06; E-04/E-05/E-09. |
| C04 · Agenda/replanificación · **7** | C04-A: día/rango/sin horario muestran todas las fuentes y páginas con fecha/zona correctas. C04-B: planificación de tarea conserva source_kind/goal_task_id y su completitud de origen. C04-C: apply mueve exactamente lo confirmado una vez; previews vencidos/obsoletos se rechazan; DST no desplaza silenciosamente horarios. | [Agenda](agenda.md) y pruebas existentes; frontend conectado solo parcialmente. | P-07; E-05/E-06/E-14. |
| C05 · Foco · **11** | C05-A: iniciar/pausar/reanudar/finalizar/abandonar y consultar historia/detalle resulta coherente. C05-B: 10 min trabajo + 5 pausa + 10 trabajo = 20 min efectivos, sin dobles eventos. C05-C: proceso cerrado, red perdida y dos solicitudes concurrentes no pierden estado ni crean dos sesiones activas; pausa/descanso no son contexto activo de detección. | Alta/activo/fin ya existen; eventos, detalle/historia, recuperación de fin e integración móvil pendientes. | P-04/P-05; E-07/E-09/E-10. **Crítica**. |
| C06 · Captura/envío de uso · **11** | C06-A: secuencia controlada de uso produce categorías/duraciones agregadas verificables sin transmitir apps/eventos crudos. C06-B: permiso y consentimiento reales gobiernan captura/envío; unknown y huecos de cobertura se distinguen de cero. C06-C: ventanas contextualizadas y UUID estable toleran reintento/solapamiento/antigüedad sin intervención indebida y cumplen el perfil operativo soportado. | [Métricas](../app/services/metrics.py) y pruebas de contexto/ventanas; captura nativa ausente. | P-08/P-09; E-03/E-08/E-09/E-10. **Crítica**. |
| C07 · Intervenciones/feedback · **7** | C07-A: los seis estados backend se muestran sin conversiones engañosas. C07-B: respuesta, posposición e historia/feedback se conservan una vez y respetan transiciones. C07-C: explicación corresponde a estrategia real; aceptar no cuenta como pausa realizada; uso intencional no se presenta como conducta negativa. | Backend y pruebas de transiciones/feedback presentes; mapeo Flutter incompleto. | P-10/P-11; E-11/E-12. **Crítica**. |
| C08 · Preferencias · **4** | C08-A: frecuencia, pausa, zona, quiet hours, disparadores y estilo/apoyo sobreviven reinicio. C08-B: cambios tienen efecto en generación/entrega y respetan la precedencia definida abajo. C08-C: desactivar un apoyo no bloquea planificación/foco y no queda un interruptor sin efecto anunciado como activo. | Preferencias básicas y frecuencia 6/4/1 presentes; controles adicionales pendientes. | P-03/P-15; E-02/E-03/E-15. |
| C09 · Mensajes/sugerencias · **3** | C09-A: CRUD y reintentos conservan mensajes/referencias propias sin duplicarlos. C09-B: activo/momento/contexto/prioridad gobiernan aparición y desactivación. C09-C: sugerencias distinguen mensaje personal, regla y ML; sin evidencia muestran ausencia de recomendación, no un patrón inventado. | CRUD/momentos existen; aparición automática y creación idempotente pendientes. | P-14/P-16; E-09/E-15. |
| C10 · Pausas · **5** | C10-A: los diez tipos tienen IDs/duraciones coherentes entre catálogo y UI. C10-B: inicio, fin/abandono, tiempo efectivo e historia se guardan una vez con referencias propias. C10-C: aceptar intervención no incrementa completadas; notas/reflexiones permanecen locales. | Dos ejercicios backend y diez tipos Flutter; falta registro de ejecución. | P-11; E-12/E-13. |
| C11 · Bienestar · **4** | C11-A: ánimo/energía 1–5 se conservan al reiniciar, con elección de almacenamiento explícita. C11-B: envío numérico requiere consentimiento propio; rechazarlo mantiene modo local y notas nunca viajan. C11-C: rango, exportación y borrado incluyen lo autorizado; no se infiere ánimo desde uso. | Store Flutter en memoria; no hay contrato/backend de check-in. | P-12/P-17; E-03/E-13/E-16. |
| C12 · Analítica · **7** | C12-A: registros controlados producen totales de uso/foco efectivo/pausas/tareas/hábitos/intervenciones verificables. C12-B: rango/zona/medianoche/DST y periodos equivalentes tienen semántica explícita. C12-C: falta de datos/cobertura y muestras insuficientes se muestran; no hay contadores demo ni historia reconstruida desde un estado actual. | Resumen móvil UTC y agregados básicos; nuevas fuentes/series y cliente pendientes. | P-13; E-04/E-12/E-13/E-14. |
| C13 · Avisos locales · **5** | C13-A: permisos/canales se consultan realmente y los avisos autorizados aparecen una vez. C13-B: edición/completitud/borrado/reinicio/cambio de zona cancelan o reprograman correctamente. C13-C: quiet hours/denegación/posposición y límites Android tienen efecto; no se promete push o entrega inmediata no soportada. | Preferencias backend presentes; integración Android de avisos ausente. | P-15; E-03/E-11/E-15. |
| C14 · Privacidad/exportación · **6** | C14-A: se separan aviso, permisos y consentimientos; aislamiento impide cruces de perfil. C14-B: borrado con respuesta perdida elimina grafo nuevo/anterior, texto local, cola, credencial y avisos sin recrear perfil. C14-C: exportación propia y política de retención/bundles/backups respetan las decisiones de datos; no salen secretos ni datos ajenos. | Consentimientos/aislamiento/cascadas existentes; exportación/retención y borrado móvil pendientes. | P-17; E-03/E-13/E-16/E-17. **Crítica**. |
| C15 · Persistencia/offline · **5** | C15-A: operaciones sobreviven cierre sin red y sincronizan respetando padres/hijas e IDs. C15-B: reintento de creación y respuesta perdida no duplican registros; conflictos y errores son visibles. C15-C: 401/revocación/borrado detienen cola propia sin reenviar datos de otro perfil ni marcar éxito falso. | Idempotencia backend por recurso, almacenamiento local parcial; no hay cola durable de producto. | P-16; E-01/E-07/E-09/E-16/E-17. **Crítica**. |
| C16 · ML · **8** | C16-A: bundle/configuración → entrenamiento/reporte → artefacto compatible → inferencia es reproducible, versionado y con rollback probado. C16-B: piloto/dataset real consentido y test independiente cumplen el protocolo ML-01 congelado; sintéticos no certifican eficacia. C16-C: activación corresponde al modelo evaluado; fallos abstienen, evaluación paralela no interviene y feedback/revocación tienen trazabilidad. | Entrenamiento/evaluación, extracción e inferencia optativa existentes; no hay dataset real ni modelo aprobado. | ML-01…ML-08; E-18/E-19/E-20. **Crítica**. |

La evidencia técnica inicial se apoya en backend `5ff246a` y frontend `14bee2d`.
La revisión previa de este día ejecutó 1.695 pruebas locales, Ruff y Mypy aprobados;
270 pruebas PG se excluyeron. No se vuelven a atribuir esas ejecuciones a P-00 ni a
versiones futuras. Sus resultados y límites están en el plan.

### Puertas de salida, independientes del puntaje

| Puerta | Resultado exigido | Evidencia pendiente |
| --- | --- | --- |
| G01 · Calidad/persistencia | Checks backend/Flutter, PostgreSQL aislado, migraciones y compatibilidad de versiones aprobados. | CI del commit final y reporte de instalación/actualización; P-01/P-20. |
| G02 · Android real | APK API firmado/configurado, sin localhost/demo, recorridos críticos en dispositivo físico y versiones soportadas. | APK + hash/versión, matriz de dispositivos y resultados E-*; P-19/P-20. |
| G03 · Operación | HTTPS/readiness, alertas, rendimiento, batería y restauración/rollback cumplen los objetivos siguientes. | Mediciones y ensayo de recuperación; P-18/P-20. |
| G04 · Integridad y ML | Ningún fallo crítico; modelo real aprobado, versión y limitaciones trazables; sin procesamiento no consentido. | Defectos cerrados, informe ML-07 y recorrido E-20; P-20. |

## Semántica funcional decidida para implementación

1. **Identidad:** un perfil anónimo por credencial válida; perder toda la credencial
   impide recuperarlo en esta versión. Reinicio/restauración no genera otro perfil.
   Un logout que revoque la única sesión exige explicar pérdida de acceso y nunca
   se confunde con borrado total. La UI no anuncia respaldo recuperable.
2. **Objetivo completo:** acción explícita `is_completed` conforme a ADR-0007.
   Completar todas las tareas calcula 100% de progreso, pero no finaliza el objetivo.
   Sin tareas, progreso 0. Archivo conserva historia y congela cambios como hoy.
3. **Metadatos de objetivo:** título, fecha límite informativa, duración deseada,
   categoría visual y frase de apoyo siguen locales en anon-v1. El horario real de
   planificación se conserva en AgendaItem; el de foco en FocusSession. No se
   prometen reportes remotos de vencimientos que el servidor no conoce. Si una frase
   se guarda como PersonalMessage, se aplica su excepción y elección de almacenamiento.
4. **Tarea planificada:** referencia una GoalTask propia con `source_kind=goal_task`;
   no es una copia personal con un goalId local. Su cumplimiento cambia el origen.
5. **Foco:** una sesión sin finalizar por perfil, incluidos estados pausados; bloques
   activos, pausa y descanso separados. Duración efectiva es la suma de intervalos
   activos validados, nunca toda la diferencia entre inicio/fin. La pausa no amplía
   automáticamente una intención técnica ni atribuye trabajo durante descanso.
   P-04 fijará la representación wire y reglas de reloj/fin idempotente coherentes con esto.
6. **Intervención/pausa:** accepted no significa ejercicio completado; la ejecución
   de pausa es un recurso propio con inicio/resultado y vínculo opcional.
7. **Calendario:** instante UTC para eventos; fecha/hora de pared + zona IANA para
   planificación. El cliente envía su fecha local explícita. No se reinterpretan
   eventos anteriores al cambiar zona. Una hora DST inválida se rechaza; una ambigua
   exige resolución explícita antes de programar aviso/foco. No hay desplazamiento silencioso.
8. **Hábitos:** resumen con configuración actual, como el contrato vigente. No se
   ofrece serie de programación histórica hasta incorporar vigencias; sí se conservan
   los cumplimientos reales por fecha. No se inventa duración de hábito para replanificar.
9. **Frecuencia:** activar una intención aplica frequent=4, balanced=2, calm=1 como
   máximos de generación móvil de 24 h ([BE-10](intervention-preferences.md)). Un ajuste manual posterior
   cambia el máximo efectivo hasta una nueva activación, que vuelve a aplicar el elegido.
   Replays históricos no alteran preferencias. Ninguno de esos cambios reinicia el
   contador de intervenciones ya generadas ni modifica pausa/zona/quiet hours.
10. **Estilo/apoyo:** breve, reflexivo o práctico, seleccionable y desactivable por
    persona; son claves técnicas para plantillas, no texto libre ni variables ML.
    Disparador desactivado, procesamiento revocado, pausa temporal y quiet hours vetan
    la intervención/aviso correspondiente antes de entregar. Los cambios manuales prevalecen
    sobre propuestas adaptativas; las propuestas no editan silenciosamente preferencias.
11. **Uso/ML:** la dirección personal no constituye contexto técnico. Sin categoría
    conocida/contexto válido se conserva abstención. Unknown, permiso ausente y falta
    de cobertura no equivalen a cero uso. Redes, ocio y descanso no son desviación por sí mismos.
12. **Historia:** métricas tardías pueden alimentar historia pero no avisos actuales;
    fin/eventos de foco y pausas deben permitir reintento sin duplicar. Estadísticas
    declaradas históricas necesitan eventos/fechas reales y fuentes identificables.

## Decisiones de datos y retención a implementar

Son políticas técnicas de anon-v1 para revisar en este PR, no una afirmación de
cumplimiento normativo ni plazos ya ejecutados por el backend. Se incorporarán en
contratos, avisos y limpieza de P-03/P-12/P-17 antes de habilitar módulos nuevos.

| Datos | Dónde y propósito | Política de esta versión |
| --- | --- | --- |
| Credencial | Almacenamiento seguro Android; solo hash en servidor. | Hasta revocación/borrado; no incluirla en exportaciones/informes. Sesión no equivale a cuenta recuperable. |
| Títulos/frases/notas personales | Locales, separados por API/perfil. | Hasta borrado explícito de dato/perfil o datos de app; sin envío a entrenamiento. No prometer supervivencia a desinstalación. |
| Objetivos/tareas/hábitos/agenda e intención | Identificadores, claves y configuración técnica remotos para operar el producto. | Hasta archivo/borrado por persona o borrado de perfil. Archivo no es borrado. Historia técnica conforme a criterios anteriores. |
| Mensajes personales | Texto 1–120 autorizado por BE-S27, en servidor. | Hasta eliminar mensaje/perfil; activos y momentos gobiernan aparición. Su contenido queda fuera de ML y de logs. |
| Métricas agregadas y snapshots | Backend, solo con usage_metrics_processing vigente. | Ventana de retención 90 días desde fin observado; limpieza diaria. No borrar antes datos necesarios de una exportación ya iniciada sin coordinar su snapshot. |
| Eventos de foco y ejecuciones de pausa | Backend para recuperación e historia del perfil. | Sesiones finalizadas y eventos, 365 días desde fin; activas no se expurgan como terminadas. Después solo agregados propios no identificadores de terceros, si se acuerdan en P-13/P-17; no conservarlos implícitamente. |
| Check-in ánimo/energía | Local por defecto; sincronización numérica opcional para historia propia. | Servidor solo si la persona concede un nuevo propósito `wellbeing_history` con aviso versionado. Valores 1–5, instante/zona/UUID; sin nota. Retención remota 90 días, limpieza diaria; elección local permite borrado/exportación local. |
| Etiquetas y bundles ML | Etiquetado voluntario + model_training vigente; almacenamiento privado externo al repositorio para bundles. | Muestras y bundles de trabajo hasta 90 días; excluir revocados y reconstruir bundles afectados antes del siguiente entrenamiento/promoción. Procedencia restringida; pseudónimo no se presenta como anonimato irreversible. |
| Artefacto y reporte ML | Registro privado de versiones; no publicar datos del piloto. | Conservar modelo activo y versión previa elegible para rollback; reportes agregados hasta 365 días. P-17/ML-08 fijan retirada/reentrenamiento por datos revocados; no prometer desentrenamiento instantáneo. |
| Backups | Cifrados y restringidos, separados del servicio activo. | Retención 30 días; borrar perfil inmediatamente en base activa y aplicar registro de supresión antes de exponer una restauración. No afirmar borrado físico instantáneo del backup inmutable. |
| Cola móvil y avisos | Solo perfil/entorno correspondiente; estado mínimo de reconciliación. | Revocación detiene y descarta envíos del propósito afectado; borrado limpia todo. Operaciones antiguas de producto no se descartan silenciosamente; 403/409/422 quedan resueltas o visibles. |

Si bienestar se guarda solo localmente, los reportes remotos no lo incluyen ni lo
infieren. La UI combina datos localmente cuando se requiere. Rechazar sincronización
de bienestar o entrenamiento mantiene operativos foco, agenda y consulta de datos propios.

Métricas/snapshots y etiquetas tienen plazos distintos según su propósito: un bundle
ya extraído no autoriza conservarlo fuera de la política de retiro. P-17 implementará
catálogo de bundles y supresión sin exponer IDs directos al entrenamiento.

## Perfil Android y objetivos medibles

Plataforma objetivo: **Android API 24–36**, basada en minSdk 24 y compile/target 36
del SDK Flutter local revisado. P-19 fijará los valores en el proyecto y validará
compatibilidad real. Web puede servir para desarrollo; no certifica captura Android.
No se amplía soporte por inferir compatibilidad con versiones no probadas.

Matriz mínima QA de release: emuladores API 24, 33 y 36 y un dispositivo físico
API >=33 con 4 GB RAM o más. Registrar fabricante/modelo, API, versión de APK, permisos
y optimización de batería; el dispositivo concreto debe asignarse antes del ensayo.
P-08 debe verificar comportamiento bajo restricciones del fabricante elegido. Si
no se dispone del dispositivo, G02 queda bloqueada, no aprobada por el emulador.

Los valores siguientes son objetivos de ingeniería, salvo los límites RNF-12 citados.
Se validan en staging y dispositivos declarados; no se dan por cumplidos aquí.

| Objetivo | Condición y aceptación | Tarea que lo mide |
| --- | --- | --- |
| Respuesta local/API/IA | RNF-12: interacción local aprox. <=1 s, consulta remota <=3 s, IA <=5 s. Reportar p50/p95/máximo y solicitudes excedidas; p95 debe cumplir y cada exceso mostrar espera sin bloquear navegación. | P-18/P-19/P-20. |
| Perfil de carga | Staging con datos sintéticos identificados: 10 clientes concurrentes y 1.000 operaciones autenticadas mixtas; p95 de consulta <=3 s, IA <=5 s, fallos 5xx <1% y cero violaciones de integridad/propiedad. Reportar mezcla, infraestructura y contención por perfil. | P-18. |
| Inferencia pura | p95 <=200 ms por vector sobre máquina de staging registrada, excluyendo red; informar tamaño del modelo/memoria. Si no se cumple, revisar ejecución antes de promoción. | ML-06/P-18. |
| Captura con foco activo | En sesión de prueba iniciada por la persona, pantalla bloqueada/red disponible y ejecución permitida por el SO: medir 30 min, cobertura >=95% del uso controlado, error agregado <=5% y p95 de recepción <=5 min desde fin de ventana. Ventanas/cuotas se diseñan en P-08/P-09 sin superar 240 escrituras/h actuales. | P-08/P-09. |
| Fuera de foco o app detenida | Sin garantía de ejecución inmediata. Mostrar última sincronización/cobertura y límites; detectar permiso revocado y reconciliar al volver. Si Android fuerza detención, no presentar vigilancia como activa. | P-08/P-15/P-20. |
| Batería | Ensayo A/B de 8 h en mismo dispositivo físico y patrón controlado, tres repeticiones: registrar consumo y variación; incremento mediano <=5 puntos porcentuales con captura activada. A/B son iguales salvo captura; si la variación no permite concluir, repetir, no aprobar por una muestra aislada. | P-08/P-20. |
| Recuperación de operaciones | Diez ciclos de pérdida de red/respuesta/reinicio con cola durable: cero pérdidas y duplicaciones; conflictos visibles. Al restablecer red, iniciar sincronización en <=30 s con app abierta. | P-16/P-20. |
| Recuperación backend | Ensayo aislado: backup diario; objetivo RPO <=24 h, RTO <=2 h. Restauración aplica supresiones y modelo/configuración compatibles antes de exponer tráfico. | P-18. |

El envío diferido no genera intervenciones antiguas: se conserva la frontera actual
de 900 s para aviso vigente salvo cambio justificado y versionado. La recolección no
se confunde con entrega de avisos. Programación exacta o servicio en primer plano
se seleccionan en P-08/P-15 según soporte real; si no alcanzan el perfil de foco
activo, C06 no pasa y se revisa la implementación o el alcance mediante otro PR.

## Datos y aceptación ML

No hay dataset real disponible. Hasta ML-07, reglas deciden intervenciones reales;
un RF sintético solo puede operar en pruebas identificadas o evaluación sin aviso.
No se cambia el backend predeterminado ni se activa entrenamiento al aceptar un PR.

ML-01 debe fijar objetivo/etiquetas antes de recolectar: «aceptó una intervención» no
se toma como verdad de divergencia sin validación. El protocolo deberá incluir
ventanas con y sin intervención, separación por propietario/tiempo según población,
test independiente y presupuesto de falsos avisos. Los objetivos precision >=0,80 y
recall >=0,70 del plan siguen siendo propuestas para revisar en ML-01; P-00 no los
presenta como eficacia demostrada ni cierra esa tarea por adelantado.

## Entrega P-00 y siguiente paso

- [x] Alcance anónimo y exclusiones explícitos, manteniendo visible el catálogo histórico.
- [x] Matriz de 16 capacidades, pesos 100, 48 criterios y cuatro puertas de salida.
- [x] Semántica de completitud, foco, pausas, agenda/zona y frecuencia decidida.
- [x] Límite de texto privado, metadatos de objetivos, bienestar optativo y retención definidos.
- [x] Plataforma/dispositivos y objetivos de rendimiento/captura/batería/recuperación establecidos.
- [x] Línea base técnica separada de evidencia Android y eficacia ML.
- [x] Confirmación del solicitante sobre el PR #34 y las decisiones de anon-v1.

P-01 comienza solo después de esa confirmación. Retirar cuentas demo, ampliar API,
migrar tablas y activar mediciones/ML se implementará en las tareas asignadas.

Referencias: [ADR-0001](adr/0001-data-boundary.md),
[ADR-0007](adr/0007-goals-tasks-and-local-content.md),
[trazabilidad y RNF-12/R-05](traceability.md),
[auditoría conjunta](auditoria-frontend-backend.md).
