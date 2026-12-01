# Eunora

Aplicación móvil de bienestar digital desarrollada en Flutter. Eunora apoya la gestión de intenciones, foco, hábitos, agenda, pausas conscientes, bienestar y uso responsable de la tecnología.

## Tecnologías

- Flutter y Dart
- FastAPI
- PostgreSQL
- API REST bajo `/api/v1`
- GitHub Actions para formato, análisis, pruebas y compilación Android

## Estructura principal

```text
lib/
├── main.dart
├── app/
│   ├── app_dependencies.dart
│   ├── eunora_app.dart
│   └── eunora_shell.dart
├── core/
│   ├── config/
│   ├── network/
│   ├── storage/
│   └── theme/
├── features/
│   ├── agenda/
│   ├── analytics/
│   ├── auth/
│   ├── focus/
│   ├── goals/
│   ├── habits/
│   ├── home/
│   ├── intentions/
│   ├── messages_interventions/
│   ├── onboarding/
│   ├── pause/
│   ├── profile/
│   └── wellbeing/
└── shared/
    └── widgets/
```

Cada feature separa, según corresponda:

- `domain/`: modelos y contratos.
- `data/`: implementaciones demo, locales o remotas.
- `pages/`: pantallas.
- `widgets/`: componentes visuales.
- Archivo barrel de la feature para centralizar exports.

## Modos de datos

Actualmente se encuentran disponibles:

```text
demo
empty
api
```

El arranque predeterminado usa `api`, sin datos precargados. `demo` y `empty`
se conservan únicamente como opciones explícitas de desarrollo/pruebas mediante
`EUNORA_DATA_MODE`; no son un fallback ante errores de red.

Ejecutar con datos demo:

```powershell
flutter run --dart-define=EUNORA_DATA_MODE=demo
```

Ejecutar con estados vacíos:

```powershell
flutter run --dart-define=EUNORA_DATA_MODE=empty
```

El modo `api` conecta los adaptadores HTTP con FastAPI y usa sesión anónima real.
Consulta [P-02: sesión anónima](docs/SESION_ANONIMA_P02.md) y
[pruebas de integración](docs/INTEGRACION_API.md). Las cuentas demo no se muestran
en el recorrido API. El acceso real por correo recupera el perfil del servidor;
los títulos y notas locales no se sincronizan entre dispositivos. Google recupera la cuenta real mediante la API.

El login y el registro reales usan las pantallas oficiales de `features/auth/pages`,
con el fondo, campos y botones del diseño botánico. El formulario espera la
confirmación de la API y conserva sus errores visibles; no muestra acceso exitoso
por una simulación de Google: el token se verifica en el backend. El perfil reutiliza su layout visual original.

## Backend

El backend se ejecuta de manera independiente desde la carpeta hermana `backend/` del monorepo.

URL predeterminada de la API local:

```text
http://127.0.0.1:8000/api/v1
```

La URL puede configurarse al ejecutar Flutter:

```powershell
flutter run `
  --dart-define=EUNORA_API_BASE_URL=http://10.0.2.2:8000/api/v1
```

Para desarrollo local, el emulador puede usar la URL `10.0.2.2` anterior.

## Sesiones

El acceso por correo y Google requiere backend con migración `20261130_0025`: registro,
login y recuperación de sesión, sin guardar contraseñas en el dispositivo.
La recuperación de contraseña por correo queda pendiente. Al salir de
Eunora, foco/descanso continúan; la pausa es explícita. El foco confirmado tiene
aviso Android en curso y permite «Probar aviso en 10 segundos», sin registrar una
intervención ficticia. Se respetan los ajustes de notificaciones de Android.

El backend utiliza sesiones anónimas con token opaco y encabezado:

```text
Authorization: Bearer <session_token>
```

El recorrido API guarda la credencial y sus operaciones pendientes en almacenamiento
seguro mediante `SecureCredentialStore`. `SharedPreferences` conserva texto privado
local de los adaptadores, separado por servidor/perfil; no contiene el Bearer.

## Validación

Antes de subir cambios:

```powershell
dart format lib test
flutter analyze
flutter test
flutter build apk --debug
```

El workflow de GitHub ejecuta automáticamente estas comprobaciones en `main` y ramas `dev/**`.

## Documentación

La documentación complementaria se encuentra en `docs/`:

- `ARQUITECTURA.md`
- `NAVEGACION.md`
- `PENDIENTES.md`
- `CHANGELOG.md`
- Documentos técnicos de cada flujo implementado

## Estado de integración

El modo API conecta sesión anónima persistente y adaptadores de intención, objetivos,
tareas, hábitos, mensajes y agenda básica. P-02 completa recuperación, rotación y
revocación de sesión. [P-05 conecta foco y recuperación](docs/FOCO_API_P05.md).
[P-06 alinea objetivos, tareas y hábitos](docs/OBJETIVOS_HABITOS_P06.md).
La analítica completa y los demás
pendientes se entregan por separado; las pruebas con mocks no certifican Android real.

P-09 conecta los agregados Android con `usage-metrics`: agrupa ventanas contiguas
durante unos cinco minutos, separa cambios de contexto y transiciones confirmadas
de foco, y vacía el tramo restante cuando termina el trabajo. Cada categoría usa
su duración real dentro de la ventana; no se inventan instantes de cambio de app.
La cola guarda UUID y cuerpo antes del POST, separados por API/perfil; los
reintentos conservan el mismo contenido, verifican propietario autenticado y
respetan `Retry-After` y un intervalo mínimo de 16 segundos entre intentos.
Los rechazos definitivos quedan visibles para revisión y reintento explícito.
La cola y los recibos locales se limitan a 24 h y 4096 operaciones pendientes;
los vencidos sin confirmar se muestran en Ajustes. Los agregados locales se
conservan para consultar cobertura, sin tokens, nombres de apps ni eventos crudos.

El envío exige permiso de uso, consentimiento de procesamiento vigente y foco
reconciliado; una revocación elimina pendientes y un nuevo otorgamiento no revive
ventanas anteriores. La cobertura parcial llega como `coverage_complete=false`
y el backend se abstiene de intervenir o generar muestras válidas. Los huecos
no equivalen a uso cero. Los envíos se procesan mientras vive el proceso Flutter;
al reabrir se recuperan los pendientes, sin prometer trabajo de red con la app
cerrada. Se requiere el backend con migración `20261108_0017`. La prueba física de
captura de P-08 no sustituye la aceptación del envío P-09 en el teléfono, ni una
medición de batería ni la certificación del 90 %.

P-10 conecta las cinco respuestas de intervención, el historial y el feedback con
sus estados reales. Una acción se guarda por servidor/perfil antes de enviarse;
los reintentos conservan UUID y contenido, respetan `Retry-After` y verifican el
evento confirmado. Solo un rechazo definitivo confirmado permite descartar
explícitamente una respuesta sin aplicar. La explicación y versión de estrategia
proceden del servidor. Aceptar no registra una pausa realizada. El aviso dentro
de la app consulta las candidatas permitidas por el backend al volver, recibir
métricas o actualizarse en primer plano; no añade notificaciones de Android.
Requiere el backend P-10 (detalle, lectura de feedback y UUID en el historial).
La prueba física del ciclo intervención → respuesta queda pendiente.

P-11 conecta las diez pausas con `/exercises` y `/exercise-executions` (backend
con migración `20261110_0018`). Inicio, finalización y abandono se guardan por
perfil con UUID estables; una respuesta perdida conserva el mismo cierre para
reintentar. El catálogo permite recuperar pendientes y consultar historia paginada.
Aceptar una intervención sigue siendo distinto de completar una pausa; desde una
intervención aceptada se puede iniciar una ejecución vinculada. La duración efectiva
excluye las pausas del temporizador. Tras reiniciar, un inicio sin cierre se puede
abandonar con duración desconocida (`null`). El borrador de descarga mental queda únicamente
en el dispositivo y separado por servidor/perfil; el resultado enviado no lleva texto.
No se solicita una nueva prueba física hasta la ronda concentrada acordada al
aproximarse al 80 % funcional; esta entrega no certifica el 90 %.

P-12 añade persistencia local de ánimo/energía y envío numérico optativo con
consentimiento propio. Bienestar → Gestionar registros permite consulta paginada,
exportación con notas optativas y borrado recuperable. [Contrato móvil y límites](docs/p12-wellbeing.md).

P-13 conecta Resumen, Tiempos, Progreso y Perfil a fuentes reales, con rangos y zona
IANA, cobertura y ausencia de dato explícitas. El bienestar privado se combina
localmente sin enviar notas. [Contrato móvil y límites](docs/p13-analytics.md).

P-14 presenta mensajes activos en su contexto y sugerencias por reglas con motivo
y fuente. Los límites de repetición sobreviven al reinicio por servidor/perfil;
sin evidencia no se inventa una recomendación y el preset sigue siendo tu elección.
[Contrato móvil y límites](docs/p14-support.md).

P-16 guarda operaciones de objetivos/tareas, hábitos, agenda, intenciones, mensajes,
preferencias y consentimientos antes del HTTP. Conserva UUID, orden y respuestas
confirmadas tras reabrir; los pendientes aparecen en «Sincronización». Un conflicto
requiere revisar el recurso y no se muestra como éxito. La cola se separa por API y
perfil, respeta backoff y se detiene al revocar sesión o iniciar borrado. Requiere
backend `20261112_0021` para los UUID de mensajes/consentimientos y `If-Match`.
Los journals de foco, uso Android, intervenciones, pausas y bienestar se conservan.
Reintenta en primer plano; no promete envíos con la app cerrada. Borrado/exportación
integral siguen en P-17, sin nuevas pruebas físicas ni certificación del 90 %.
