# Captura Android: reconstrucción y aceptación global

Base: `origin/main`, `f6c2265dcad0db6933bc3df99c0e945a6b99ea74`.
Rama: `codex/fix-android-usage-capture-global`. Auditoría: 24-11-2026.

## Diagnóstico

La prueba física comunicada mostró 1319 s de foco, 0 s de uso externo y 1317 s desconocidos, sin POST nuevos encontrados en Railway. Esto demuestra falta de evidencia útil, **no una causa única ni un defecto exclusivo de un fabricante**. No se ha repetido esa prueba en esta tarea.

Tres regresiones fallaron sobre la base y pasan tras la corrección:

| Caso | Causa reproducida | Corrección |
| --- | --- | --- |
| Actividades huérfanas al volver a Eunora | La semilla propia añadía un candidato sin retirar candidatos anteriores, aunque existiera evidencia directa de Eunora en pantalla completa. El cierre de Eunora dependía de `UsageEvents`. | Ancla propia con visibilidad y foco de ventana confirmados; señales de su ciclo de vida, incluida la pausa con su clase conocida. Una reanudación propia sustituye la semilla sintética. |
| Inicio o recuperación con app externa abierta | El cursor solo consultaba desde el comienzo autorizado; un `RESUME` anterior no podía establecer el estado inicial. | Historia acotada en memoria para reconstruir estado, sin generar tiempo ni aperturas anteriores al inicio. |
| Cierre publicado detrás del cursor | Un `PAUSED`/`STOPPED` tardío no entraba en la consulta siguiente y dejaba candidatos antiguos activos. | Relectura acotada y cierre de candidatos anteriores desde el cursor actual. No se cierra una reanudación posterior ni se reescriben ventanas publicadas. |

No se ha demostrado que la prueba física tuviera exactamente una de estas causas. La nueva información del panel permite distinguirlas en la aceptación posterior.

## Solución y límites de inferencia

- La capacidad multi-resume de API 29+ **no se interpreta como prueba de multiventana activa**. Se conserva para aceptar actividades simultáneas cuando no hay evidencia de exclusividad. La evidencia de pantalla completa procede de la propia Activity: reanudada, con foco de ventana y fuera de multiventana. No se extrapola su modo a las ventanas de aplicaciones externas.
- `MainActivity` aporta señales de reanudación, pausa, foco y cambio de multiventana. Solo una ancla propia explícita retira candidatos externos por exclusividad. Un `RESUME` externo nuevo no los retira automáticamente en Android 10+.
- `UsageCaptureCursor` consulta como máximo cinco minutos anteriores al cursor asentado, además del tramo todavía pendiente de asentamiento. El comienzo del foco puede consultar cinco minutos previos exclusivamente para estado. La cola existente conserva su margen de 2 s y su asentamiento de 60 s.
- La restauración inicial conserva pausas, cierres, bloqueo y ambigüedad. La instantánea real de pantalla/bloqueo al iniciar prevalece sobre historia antigua. Si hay varios candidatos o falta un evento que permita identificar actividad, el intervalo continúa `unobserved`.
- Los cierres tardíos comparan la fecha de reanudación de cada candidato. Una pausa vieja no cancela una reanudación nueva; los empates tardíos se conservan de forma prudente.
- Consultas vacías, nulas o fallidas son estados diferentes. Una interrupción no avanza el cursor ni se convierte en uso cero. Pausar o vencer el lease conserva el prefijo asentado y marca la cola no asentada como desconocida.
- Se mantienen ventanas disjuntas y la igualdad entre su duración y la suma de categorías, exclusión, inactividad y desconocimiento. El almacén conserva su contrato e identificadores; el uploader no recibe paquetes ni eventos crudos.

## Información observable

El diálogo existente «Información sobre la captura» conserva su ubicación y añade:

- última lectura exitosa, cantidad de eventos relevantes de la última consulta y fallo de lectura;
- punto temporal hasta el que se reconstruyó el estado, separado de la hora de consulta;
- estado observado/excluido/inactivo/desconocido/ambiguo, número de candidatos y comienzo de la ambigüedad;
- cierres tardíos recuperados y confirmación/tiempo restante del lease;
- cobertura agregada observada, excluida, inactiva y desconocida, además de los contadores y errores existentes del uploader.

Los eventos de la última consulta incluyen relecturas: **no son aperturas únicas**. Los totales del panel corresponden a las últimas 24 h; no deben confundirse con una sola sesión. Los nuevos metadatos de lectura, estado y lease solo existen en memoria, están aislados por propietario y no contienen nombres de paquetes/clases ni eventos; los agregados conservan el almacenamiento existente. La prueba del uploader comprueba su lista exacta de campos HTTP pese a recibir diagnósticos nativos adicionales.

La pausa, el cambio de perfil y el borrado no transfieren diagnósticos anteriores a otro propietario. No se cambian persistencia, backend, Railway, PostgreSQL, contratos HTTP, consentimiento, permiso de uso, lease de 120 s, idempotencia, reglas ni ML. No se implementa acumulación global off-task.

## Validación local

- Tres regresiones iniciales reproducidas en rojo sobre la base.
- **38 casos Kotlin JVM aprobados**, limitados a agregación, cursor, recuperación y lease: 19 + 5 + 11 + 3. Incluyen las semánticas modeladas de API 24/28, 29/32 y 33/36, transiciones Instagram/WhatsApp/TikTok/YouTube, launcher, cierres ausentes/tardíos, multiventana, restauración, bloqueo y fallos de lectura.
- **47 casos Flutter aprobados** de captura, uploader y diagnóstico. Incluyen ausencia/revocación de consentimiento, permiso denegado, reinicio/reintento, aislamiento, campos HTTP y layout del panel a 320/360 px.
- `dart format` solo sobre los cuatro Dart modificados; `flutter analyze --no-pub` sin incidencias; `git diff --check` aprobado.
- Pruebas instrumentadas adaptadas a la consulta retrospectiva y ampliadas con comprobación de diagnóstico y aislamiento. **No ejecutadas**. Las pruebas JVM modelan eventos; no ejecutan distintas versiones del sistema Android.
- No se compiló APK ni se iniciaron emuladores o dispositivos físicos. Gradle se utilizó para pruebas JVM y compilación Kotlin, sin tareas de empaquetado APK ni exclusiones especiales. Commit con `[skip ci]`, sin cambios de workflows.

## Corrección P2: cierre histórico anterior al inicio autorizado

La regresión sobre `46fac5f3f44d254f7247db4b0c1962ebd3ed7fd9` restaura un `RESUME` de Instagram en 290000 ms, inicia la captura autorizada en 300000 ms y recibe el `PAUSE` de 295000 ms solo en la segunda lectura. Falló antes del cambio: se esperó un cierre recuperado y se obtuvo cero.

El cambio de producción elimina únicamente el límite inferior `authorizedStart` del filtro de reconciliación. La consulta sigue acotada a cinco minutos retrospectivos y `reconcileClosures` exige el mismo paquete/actividad y un `resumedAt` estrictamente anterior al cierre tardío. Los empates y las reanudaciones posteriores se conservan; no se reproducen reanudaciones históricas ni aperturas nuevas.

Después del cambio, **19 pruebas JVM aprobadas**, sin fallos, errores ni omisiones: 14 de `UsageRecoveryTest` y 5 de `UsageCaptureCursorTest`. Comando: `:app:testDebugUnitTest --tests 'com.example.eunora.usage.UsageRecoveryTest' --tests 'com.example.eunora.usage.UsageCaptureCursorTest'`. Compilación Kotlin y `git diff --check` aprobados; se mantienen las advertencias previas de Gradle/Kotlin/AGP.

Las tres regresiones añadidas comprueban el cierre preautorización tardío, la selección de su candidato y la protección de reanudaciones posteriores o de igual fecha. Verifican también que las ventanas publicadas no cambian, no hay tiempo previo al foco ni aperturas reconstruidas, la ambigüedad permanece `unobserved` y las duraciones forman una partición exacta. En el caso principal se conserva la ventana ya publicada de 60000 ms y solo los 30000 ms siguientes pasan a desconocidos.

Consentimiento, permisos, lease de 120 s y contratos permanecen intactos. No se repitieron pruebas Flutter ni suites completas; no se ejecutaron APK, emuladores ni dispositivos físicos. Commit con `[skip ci]`.

## Riesgos residuales y matriz pendiente

| Plataforma | Evidencia local | Aceptación de sistema pendiente |
| --- | --- | --- |
| API 24–28 | Semántica de foreground único y partición probadas en JVM. | Eventos reales de UsageStatsManager, cierre y permisos. |
| API 29–32 | Multi-resume, cierres tardíos, ancla propia y ambigüedad probados en JVM. | Pantalla completa/multiventana real y callbacks de Activity. |
| API 33–36 | Mismas reglas conservadoras y seguridad/lease probados localmente. | Permisos, servicio en primer plano y restricciones energéticas reales. |

No se certifican todos los fabricantes a partir de pruebas unitarias. Si una aplicación externa omite todo cierre, no hay ancla propia posterior y las APIs no ofrecen otra evidencia suficiente, no es seguro elegir el último `RESUME`: la ambigüedad continúa y se hace visible en el panel. Si el inicio de la app queda fuera de la historia acotada tampoco se inventa un estado inicial.

Una publicación posterior a los 62 s de asentamiento puede contradecir historia ya publicada. La recuperación solo corrige el estado futuro y no altera métricas ya enviadas. La puntualidad y fiabilidad del registro del sistema requieren aceptación física. La destrucción del motor, suspensión de CPU, revocación o ausencia de confirmación siguen deteniendo la lectura; la renovación no rellena el hueco ni habilita un servicio nuevo desde segundo plano.

Fuentes primarias: [UsageEvents.Event](https://developer.android.com/reference/android/app/usage/UsageEvents.Event), [Activity y sus callbacks](https://developer.android.com/reference/android/app/Activity), [multi-resume de Android](https://source.android.com/docs/core/display/multi_display/multi-resume). Estos callbacks describen la propia Activity; UsageEvents no expone una consulta universal de ventana superior de terceros.

## Protocolo único de aceptación física posterior

Este protocolo sustituye, **para la captura de este PR**, al protocolo de captura anterior. No se ha ejecutado automáticamente.

1. Instalar posteriormente, con autorización, una APK del SHA aprobado en modo API. Registrar SHA, modelo y API. Usar un perfil propio de prueba sin borrar su historial ni cambiar umbrales/estrategia del servidor. Conceder permiso de uso y consentimiento vigente. Registrar el estado inicial del panel y sus totales T0 para comparar incrementos de la sesión, no las últimas 24 h completas.
2. Iniciar un foco sincronizado de al menos 15 minutos. Mantener Eunora visible 30 s. Salir normalmente al launcher y abrir Instagram, WhatsApp, TikTok y YouTube en pantalla completa, unos 45–60 s por app. Hacer una pasada volviendo a Eunora entre apps y otra cambiando directamente entre apps. Anotar tiempos aproximados, sin recoger contenido ni eventos personales.
3. Volver a Eunora y mantener el foco activo al menos 90 s para asentar la última transición. Revisar última lectura exitosa, eventos relevantes, punto reconstruido, ambigüedad y lease. Deben aumentar los tiempos de categorías observadas cuando hay evidencia suficiente; Eunora se excluye. Una lectura exitosa con cero eventos no demuestra uso cero. Conservar como desconocido cualquier tramo ambiguo.
4. Durante la misma sesión comprobar una transición de pantalla apagada/bloqueada y desbloqueo. Comprobar también multiventana si el sistema la permite. No exigir clasificación de un tramo con actividades simultáneas: debe conservarse la ambigüedad, sin duplicar duración.
5. Comprobar el estado del uploader y, mediante las consultas operativas ya disponibles, que los agregados confirmados corresponden a los incrementos observados. Deben conservar foco, categoría, intervalo, duración y cobertura. La ausencia de una intervención no invalida por sí sola la captura: la evaluación y acumulación del backend quedan fuera de este PR.
6. Pausar/reanudar el foco, denegar temporalmente acceso de uso y restaurarlo. Verificar detención y posterior segmento autorizado. Probar pérdida de confirmación por red/restricción del sistema: no debe haber nueva lectura sin autoridad vigente ni reconstrucción del hueco. El vencimiento exacto de 120 s está cubierto en JVM; una denegación HTTP puede detener antes.
7. Terminar el foco o revocar el consentimiento y verificar que no se reanuda la lectura. Abrir otra sesión/perfil de prueba únicamente si ya existe: sus ventanas y diagnósticos no deben mostrar los del propietario anterior.
8. Concluir con SHA, plataforma, incrementos de cada componente de cobertura, lecturas/eventos, estado de lease/uploader y cualquier tramo no resoluble. Repetir este mismo protocolo por cada familia de API pendiente. No sustituirlo por resultados de un solo fabricante, alterar métricas ni activar intervenciones artificiales.
