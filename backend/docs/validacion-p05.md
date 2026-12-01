# P-05 — Foco Flutter conectado y recuperable

Fecha: **7 de noviembre de 2026**. Confirmada por el solicitante tras los merges
frontend #11 (`425b67d`) y backend #39 (`1b936af`); requiere el backend
P-04 ya fusionado en #38 (`a5910f9`). Base Flutter: main `d5e5c23`, merge de #10.
La implementación vive en `FacundoLazo71/eunora-frontend`, rama
`codex/p05-focus-integration`. Este PR backend solo mantiene documentación.
Commit frontend revisado: **`bb9e48636301b790a45d0a14f81d306f3e7a1ce3`**.
[Validación publicada: Flutter CI #123](https://github.com/FacundoLazo71/eunora-frontend/actions/runs/42378057463).

Se reutilizan las pantallas de preparación, temporizador, descanso y resultado.
En modo API se conectan inicio, eventos, fin/abandono y recuperación al contrato
existente. Demo y empty conservan su temporizador local.

Un journal de foco en SharedPreferences, separado por URL/perfil, conserva plan
local, eventos confirmados y operaciones pendientes con UUID/cuerpo completos.
Se guarda antes de enviar. Los reintentos son secuenciales y conservan sus claves
e instantes; una respuesta perdida no habilita crear otra sesión. Un conflicto
no se transforma en éxito: la recuperación del estado confirmado exige una elección
explícita y primero consulta el servidor, conservando pendientes si falla esa consulta.

El reloj API usa instantes y fases persistidos, sin contar ticks ni sumar descansos.
Al recuperar un proceso interrumpido se registran los límites del bloque/descanso,
sin arrancar otro bloque automáticamente. Bloquear pantalla no pausa por sí solo
el foco API. Un inicio sin confirmar no inventa un instante de inicio. La sesión
anterior con tiempo desconocido conserva esa ausencia de dato.

Los títulos, mensajes y tareas permanecen locales. La preparación resuelve tareas
por ID real y el check usa el PATCH existente de GoalTask, sin completar tareas
al terminar foco. Inicio muestra tiempo efectivo total confirmado por la API;
si hay pendientes o historia con duración desconocida, conserva ausencia de dato.
Los periodos, series y agregados optimizados siguen en P-13.

La lectura local del perfil permite recuperar el foco tras reiniciar sin red;
no autentica llamadas HTTP. Un 401 o credencial revocada siguen abriendo la pantalla
de recuperación de sesión. No se crea una identidad de reemplazo por esos errores.

## Validación y límites

Validación local final tras corregir P1/P2 del PR #11: **322 pruebas Flutter
aprobadas y una prueba live omitida** (48 s), incluidas 34 pruebas del protocolo
y siete recorridos API de pantalla. La evidencia incluye reconciliación de inicios
rechazados, descarte explícito con ausencia comprobada, conservación ante red/5xx/429
y recuperación de varios bloques sin descanso después de un conflicto.
`flutter analyze` sin incidencias; `dart format --output=none --set-exit-if-changed
lib test` aprobado en 249 archivos. Backend: Ruff, inventario OpenAPI y diff
aprobados; no se cambia código Python ni se repite la suite por cambios documentales.

Las pruebas del protocolo cubren reintentos de alta/evento/cierre con respuesta
perdida, 10+5+10 = 1.200 segundos, reinicio offline, descanso, tareas, aislamiento
por API/perfil, reloj regresivo, datos locales ilegibles, conflicto y total de Inicio.
Las pruebas de pantalla recorren controles API, recuperación de descanso, cierre
pendiente, arranque offline y bloqueo por 401; se conserva la suite demo existente.
Los resultados finales, formato, análisis y CI se registran en el PR.

La compilación local Android no pudo iniciarse porque este entorno no tiene Android
SDK. El CI Flutter compila el APK debug con `EUNORA_DATA_MODE=api`. No se ejecutó
Android físico, Doze, kill real del proceso ni la prueba live contra un despliegue;
las reconstrucciones en pruebas no se presentan como esas validaciones.

No se agregan dependencias, notificaciones, captura de uso, una cola genérica ni
cambios funcionales backend. P-16 sigue pendiente fuera del protocolo de foco.
Repetir bloques no cambia el presupuesto declarado al backend: las métricas que
lo exceden conservan la abstención definida por P-04. Las operaciones de tareas
requieren confirmación remota; su cola offline general corresponde a P-16.
C05 y la entrega al 90% no se certifican con estas pruebas. P-06 no comienza
hasta confirmar los PR de esta tarea; no se fusionan automáticamente.
