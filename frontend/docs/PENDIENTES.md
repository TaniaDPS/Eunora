# Pendientes de Eunora Frontend

## Actualización de autenticación — 1 de diciembre de 2026

- Google Sign-In, recuperación de sesión y persistencia del nombre de cuentas registradas integrados en código; despliegue y pruebas del monorepo por validar. Head `20261130_0025`.
- El apodo anónimo permanece local. La recuperación de contraseña por correo sigue pendiente.

## Estado histórico — 12 de noviembre de 2026

- **Corrección de foco para P-19/P-20:** el arranque demo pausaba el temporizador
  al salir. Se retira esa pausa automática en foco/descanso y el arranque pasa a API
  contra Railway, sin datos precargados. Aviso Android del foco confirmado y prueba
  explícita a 10 segundos, sin fabricar intervenciones ni métricas. Las intervenciones
  reales mantienen permiso, consentimiento, cobertura y reglas. Validación nativa en CI.
- P-00 a P-16 integrados: backend #50 y frontend #24. Modo API, sesión anónima,
  aislamiento, repositorios, consentimiento, métricas, bienestar y colas ya existen.
- P-17 fusionado: exportación propia, borrado recuperable, limpieza y retención.
  Ver [P-17](p17-privacidad.md). El 90% todavía no está certificado.
- **Acceso real por correo/contraseña en esta entrega**, vinculado al perfil actual,
  recuperable tras perder la respuesta. Requiere desplegar backend con migración
  `20261112_0023`; no basta actualizar el APK. Google/Firebase aplazados por el usuario.
  Pendientes: recuperación por email y verificación de titularidad del correo.
  No se transfieren textos ni consentimientos entre perfiles.
- Pendientes: CI de los SHA P-17, build/emuladores 24/33/36 y operación de
  retención/backups en staging (P-18), HTTPS, firma e identificador de release.
- Pruebas físicas al alcanzar aproximadamente el 80%, salvo P0/P1 imposible de
  comprobar por otra vía. No solicitar USB/HDB por cada PR.
- PR siempre dirigidos a main, sin merge automático. Pruebas locales afectadas;
  CI completo una vez mediante el evento normal. Sin polling ni reruns manuales.

## Archivo histórico anterior a la integración API

Las listas siguientes se conservan como referencia histórica; no describen el
estado vigente ni deben interpretarse como integración todavía pendiente.

## Estado validado

- Estructura organizada por features.
- Modos locales `demo` y `empty`.
- Cliente HTTP común creado.
- Errores HTTP representados mediante `ApiException`.
- Encabezado Bearer centralizado mediante `AuthInterceptor`.
- Almacenamiento seguro disponible mediante `SecureSessionStorage`.
- URL y timeout configurables mediante `--dart-define`.
- Stores compartidos centralizados en `AppDependencies`.
- Formato, análisis, tests y compilación Android validados por CI.

## Integración futura con backend

- Confirmar con Sebastián los contratos definitivos antes de implementar cada endpoint.
- Crear un contrato y repositorio para la sesión anónima.
- Crear, recuperar, rotar y revocar la sesión.
- Incorporar el modo `api` en `AppDependencies`.
- Crear DTOs separados de los modelos usados por la interfaz.
- Crear implementaciones `Remote*Repository` dentro de `data/`.
- Mapear errores del backend a excepciones de frontend.
- Mantener las solicitudes HTTP fuera de páginas y widgets.

## Endpoints que deberán validarse

- Sesión anónima: `/sessions/anonymous`.
- Recuperación de sesión: `/sessions/me`.
- Intenciones: `/intentions` y `/guiding-intentions`.
- Sesiones de foco: `/focus-sessions`.
- Agenda: `/agenda`.
- Objetivos y tareas: `/goals`.
- Hábitos y completados: `/habits`.
- Mensajes personales: `/personal-messages`.
- Intervenciones, respuestas y feedback: `/interventions`.
- Métricas de uso: `/usage-metrics`.
- Analítica semanal: `/summaries/weekly`.
- Perfil y preferencias: `/profiles/me`.
- Privacidad y consentimientos: `/privacy`.
- Ejercicios y pausas: `/exercises`.

## Pruebas futuras

- Mapeo entre DTOs y modelos de dominio.
- Creación y recuperación de sesión.
- Rotación y revocación de sesión.
- Sesión expirada.
- Respuestas `401`, `403`, `404`, `409`, `422`, `429` y `503`.
- Reintentos controlados cuando corresponda.
- Integración de repositorios remotos con FastAPI.

## Seguridad

- No almacenar tokens en `SharedPreferences`.
- No registrar tokens ni cuerpos con datos personales.
- No incluir tokens en mensajes de error o capturas.
- Solicitar consentimiento antes de enviar métricas de uso.
- Utilizar HTTPS en producción.
- Mantener separación por propietario en todas las solicitudes autenticadas.

## Preparación para release

- Definir el `applicationId` oficial.
- Definir la firma Android de release.
- Configurar la URL HTTPS de producción.
- Revisar permisos Android definitivos.
