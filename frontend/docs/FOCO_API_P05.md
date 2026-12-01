# P-05 — Foco API y recuperación

Fecha: 7 de noviembre de 2026. Preparada para revisión sobre main `d5e5c23`.
Requiere backend #38 fusionado (`a5910f9`), revisión `20261107_0016`.

El modo API reutiliza las pantallas de preparación, temporizador, descanso y resultado:
inicia con UUID estable, envía pausas/reanudaciones/descansos y finaliza o abandona
con un cierre recuperable. La preparación resuelve GoalTask por ID real; sus checks
usan el PATCH existente y terminar foco no completa tareas automáticamente.
Los mensajes de preparación, títulos y textos de tareas siguen en este dispositivo.

`ApiFocusSessions` mantiene un journal exclusivo de foco en el almacenamiento
existente, particionado por URL/perfil. Guarda plan local, eventos confirmados y
operaciones pendientes antes de enviarlas. Repite el mismo cuerpo, UUID e instante
ante una respuesta perdida, y sincroniza en orden. No crea una cola genérica.
Una sesión pendiente aparece como tal y no se reemplaza por otra al reintentar.
Un conflicto conserva la operación; recuperar el estado del servidor requiere
confirmación explícita y solo descarta pendientes después de consultar dicho estado.

Un inicio rechazado se reconcilia por `client_focus_id`, incluida su historia si
ya terminó, antes de volver a enviarlo. Encontrar otra sesión activa no confirma
esa clave. Descartar el inicio requiere un rechazo definitivo del POST, ausencia
comprobada en el servidor y elección explícita; el descarte vuelve a consultar.
Los errores de red, 5xx y 429 conservan el journal sin autorizar ese descarte.
Los bloques sin descanso se reconstruyen desde pausas al completar el tiempo
planificado y sus reanudaciones; las pausas intermedias conservan el mismo bloque.

El reloj usa fases e instantes persistidos. No suma pausas/descansos ni depende de
ticks de pantalla. Al volver después de un bloqueo o proceso cerrado se reconstruyen
los límites de trabajo/descanso y no comienza otro bloque automáticamente.
En modo API bloquear pantalla no pausa el foco. Demo/empty mantienen su comportamiento
local anterior. El inicio pendiente de respuesta no inventa un instante de comienzo;
una sesión heredada mantiene duración desconocida.

La recuperación local está disponible si falla la red al arrancar y existe un foco
guardado del mismo perfil. Consultar esa partición no autentica peticiones HTTP.
401, revocación y errores de credencial conservan el bloqueo de sesión de P-02;
no se crea otro perfil ni se transfiere un journal a otra identidad.

Inicio suma tiempo efectivo confirmado de las sesiones paginadas. Muestra ausencia
de dato si hay operaciones pendientes o historia con tiempo desconocido. Es el total
histórico, coherente con la etiqueta «Enfoque total»; rangos/series y agregación
optimizada corresponden a P-13. Repetir bloques no amplía el presupuesto de métricas
declarado: se conserva el límite de P-04. Las tareas se muestran confirmadas solo
tras respuesta del backend; su cola offline general sigue en P-16.

## Verificación

Resultado local final tras corregir P1/P2: **322 pruebas aprobadas, una live omitida**
(48 s), incluidas 34 del protocolo y siete recorridos API de pantalla. Análisis sin incidencias;
formato aprobado en 249 archivos. Las regresiones existentes de 401 y revocación
también aprobaron.

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug --dart-define=EUNORA_DATA_MODE=api
```

Pruebas nuevas: `test/core/api_focus_sessions_test.dart` y
`test/features/focus/focus_api_flow_test.dart`. Cubren 10+5+10 = 1.200 segundos,
pérdida de respuestas y reconstrucción del controlador, reinicio offline, fases de
descanso, tareas, contenido privado, aislamiento, conflictos y estado de Inicio.
La suite existente sigue cubriendo navegación y composición demo.
Los resultados concretos y CI se registran en el PR.

Este entorno no tiene Android SDK y no pudo compilar localmente el APK. El CI
compila explícitamente el modo API. No se ejecutaron Android físico/Doze, kill real
del proceso ni la prueba live contra un despliegue. La simulación de reconstrucción
con almacenamiento conservado no certifica esas pruebas ni C05 completo.
No se incluyen captura de uso, No molestar, avisos Android, ML ni dependencias nuevas.
