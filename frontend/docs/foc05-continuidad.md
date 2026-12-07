# FOC05 — Continuidad del temporizador y resumen

## Implementación

- El diario existente `ApiFocusSessions` importa las operaciones nativas identificadas por UUID antes de enviarlas a la API; las operaciones se conservan en almacenamiento local y se reintentan con la misma identidad.
- `FocusOngoingService.kt` actualiza la notificación en primer plano, calcula las transiciones por fecha límite, almacena las acciones localmente y expone Pausar/Abrir y Continuar/Finalizar. La vista contraída usa los componentes estándar de Android. La vista expandida usa RemoteViews con el logo existente de Eunora, etiquetas por etapa y barras de progreso verde, morada y gris. El sistema controla la cabecera, acciones y dimensiones finales.
- Cada sesión corresponde a un ciclo: enfoque → descanso → resumen. Sin descanso, finaliza al vencer el enfoque. Saltar descanso finaliza el ciclo. Repetir bloque en el resumen crea una nueva sesión con la misma configuración y tareas, con estadísticas nuevas y sin duplicar la anterior. La pausa explícita no suma tiempo de enfoque ni de descanso.
- Los avisos de cambio de etapa reutilizan el canal de foco existente, los ajustes de notificaciones y las horas tranquilas. Si no hay autorización de notificaciones, se muestra el aviso dentro de la app cuando Android informa el estado. La captura de uso se cierra en la frontera del foco; no se activa sin los permisos/consentimientos existentes.
- En caso de interrupción del proceso, se conserva el último checkpoint disponible y se reconcilia internamente el diario. No existe una opción para recuperar una sesión anterior desde Enfoque. Iniciar enfoque siempre solicita una sesión nueva: primero cierra el ciclo previo (como completado si venció, o abandonado si seguía activo), sincroniza su historial y crea un identificador nuevo. Si falla la sincronización, conserva el diario y solicita reintentar. Volver desde segundo plano a una pantalla de temporizador que sigue abierta mantiene el ciclo en curso. Un cierre forzado desde Ajustes, un apagado o la revocación de permisos no puede garantizar notificaciones ni ejecución; al recuperar el diario no se inventan intervalos durante la interrupción. Checkpoint periódico de hasta cinco segundos mientras corre el servicio. El servicio mantiene un wake lock durante el conteo, lo libera en pausa/finalización.
- La sincronización de la API se efectúa cuando Flutter puede ejecutarse. El servicio nativo no usa credenciales ni llama al servidor por sí mismo. El resumen refleja el registro local persistido incluso si la red no está disponible; conserva el aviso de sincronización pendiente.
- No se cambia el contrato REST ni se requiere una migración. El backend sigue validando el historial, las transiciones y los intervalos efectivos de enfoque. El descanso total se calcula en el cliente con los mismos eventos.

## Validación requerida (no ejecutada en el entorno de generación)

```powershell
# desde frontend
flutter pub get
dart format lib/core/api/api_focus_sessions.dart lib/core/api/focus_sync_notice.dart lib/core/reminders/focus_system_notice.dart lib/core/reminders/local_reminders.dart lib/features/focus test/core/api_focus_sessions_test.dart test/core/focus_system_notice_test.dart test/features/focus
flutter analyze
flutter test test/core/api_focus_sessions_test.dart test/core/focus_system_notice_test.dart test/features/focus
flutter test test/core/usage_capture_test.dart
flutter run --dart-define=EUNORA_DATA_MODE=api --dart-define=EUNORA_API_BASE_URL=http://10.0.2.2:8000/api/v1
```

En un emulador/dispositivo con permisos habilitados, configurar enfoque 1 min y descanso 1 min, iniciar, minimizar, verificar las transiciones Enfoque → Descanso → Sesión finalizada, pausar y continuar desde la notificación; el resumen debe mostrar un bloque, un minuto de enfoque y el descanso realmente realizado. Esperar otro minuto para confirmar que no se inicia otro ciclo. Pulsar Repetir bloque y comprobar que comienza una nueva sesión con la misma configuración y que el resultado anterior queda guardado. Repetir con la pantalla bloqueada, modo avión, permiso de notificaciones denegado y detención del proceso. Comprobar que no se producen avisos duplicados, que no se registra descanso como uso de enfoque y que Terminar por hoy abre Inicio. Probar también una finalización tras 23 segundos y otra sesión con la misma configuración.

Prueba instrumentada (Android SDK, emulador conectado): desde `frontend/android`, ` .\gradlew.bat connectedDebugAndroidTest`.
