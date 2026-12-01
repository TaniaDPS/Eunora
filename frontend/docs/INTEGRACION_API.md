# Integración con FastAPI y pruebas web

Esta rama incorpora `EUNORA_DATA_MODE=api`. Los modos `demo` y `empty`
continúan disponibles. Usa Flutter 3.47.8, sin Android Studio para web.

```powershell
flutter run -d edge --web-port 5173 --dart-define=EUNORA_DATA_MODE=api --dart-define=EUNORA_API_BASE_URL=http://127.0.0.1:8000/api/v1
```

FastAPI debe permitir los orígenes `http://localhost:5173` y
`http://127.0.0.1:5173` mediante `CORS_ALLOWED_ORIGINS`. El backend de desarrollo
se inicia con Docker Compose.

El modo API conecta el onboarding anónimo, la recuperación de sesión, la
intención personal, hábitos y completitudes, objetivos/tareas, mensajes e
intervenciones, Inicio y CRUD de actividades de agenda. El token se genera con
aleatoriedad criptográfica y se guarda con `flutter_secure_storage` antes de la
solicitud. No se registra en logs ni se persiste en preferencias comunes.

Los nombres de hábitos, objetivos, tareas y actividades permanecen locales en
`shared_preferences`, separados por API y perfil. Se envían solo identificadores
y estados definidos por el contrato. Los mensajes personales sí se envían a
`/personal-messages`; `text` se traduce a `content`, y sus momentos se traducen a
`start`, `intention_deviation` e `intervention`. Sus referencias de intención son
UUID de `GuidingIntention`, no de la intención técnica ni IDs de demo.

El temporizador, las pausas y los ajustes de perfil, salvo el ciclo real de sesión
de [P-02](SESION_ANONIMA_P02.md), siguen locales. No hay
captura UsageStats web ni cuentas por correo/OAuth. La replanificación gráfica
demostrativa no se presenta como una propuesta del servidor; falta su
integración visual. No se inventan analíticas cuando no existe una fuente API.

```powershell
flutter analyze
flutter test
flutter test test/integration/api_live_test.dart --dart-define=EUNORA_LIVE_API=true
```

La prueba live crea y elimina exclusivamente su perfil de prueba. Verifica
persistencia real, referencias, formatos, privacidad de textos, completitudes,
agenda, Preview/Apply y recuperación del perfil. Está omitida por defecto en CI
sin backend. Las pruebas de `test/core` verifican reintentos con la misma
credencial, concurrencia, Bearer, paginación y que un 401 no cree otro perfil.
