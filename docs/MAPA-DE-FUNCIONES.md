# Mapa de funciones

Verificado por rutas en la copia local. Cada fila lleva a las pantallas, al punto de entrada HTTP relacionado y al servicio. El recorrido inicial y el cambio de pantallas están en [EunoraApp](../frontend/lib/app/eunora_app.dart).

## Primer uso

La [bienvenida](../frontend/lib/features/onboarding/pages/onboarding_welcome_page.dart) inicia el recorrido que coordina [EunoraApp](../frontend/lib/app/eunora_app.dart). En modo API, [ApiSettings](../frontend/lib/core/api/api_settings.dart) prepara el borrador en SharedPreferences, recupera decisiones pendientes y guarda las áreas y preferencias antes de retirar el borrador. El permiso del teléfono y el [registro de consentimiento](../backend/app/api/routes/privacy.py) tienen puntos de entrada distintos. [Prueba del recorrido con API](../frontend/test/features/onboarding/onboarding_api_test.dart).

## Recorridos por función

La columna de persistencia indica las tablas relacionadas en modo API. Las consultas agregadas pueden utilizar varias fuentes. En demo y vacío, [AppDependencies](../frontend/lib/app/app_dependencies.dart) compone los repositorios y almacenes locales. La misma vista puede recibir datos precargados o colecciones vacías. La prueba de [inyección en analítica](../frontend/test/features/analytics/analytics_injection_test.dart) verifica la selección por modo y el paso de dependencias a Bienestar.

| Función | Entrada Flutter | Ruta y servicio API | Persistencia PostgreSQL | Prueba de referencia |
| --- | --- | --- | --- | --- |
| Acceder por correo | [sign_in_page](../frontend/lib/features/auth/pages/sign_in_page.dart) | [ruta](../backend/app/api/routes/accounts.py) · [servicio](../backend/app/services/accounts.py) | accounts, anonymous_sessions | [test_accounts](../backend/tests/integration/test_accounts.py) |
| Consultar resumen de inicio | [home_page](../frontend/lib/features/home/pages/home_page.dart) | [ruta](../backend/app/api/routes/summaries.py) · [servicio](../backend/app/services/summaries.py) | focus_sessions, usage_metrics | [test_weekly_summary](../backend/tests/test_weekly_summary.py) |
| Editar intención personal | [mi_intencion_page](../frontend/lib/features/intentions/pages/mi_intencion_page.dart) | [ruta](../backend/app/api/routes/guiding_intentions.py) · [servicio](../backend/app/services/guiding_intentions.py) | guiding_intentions | [test_guiding_intentions](../backend/tests/integration/test_guiding_intentions.py) |
| Planificar agenda | [agenda_page](../frontend/lib/features/agenda/pages/agenda_page.dart) | [ruta](../backend/app/api/routes/agenda_planning.py) · [servicio](../backend/app/services/agenda_planning.py) | agenda_items, agenda_replan_applications | [test_agenda_planning](../backend/tests/integration/test_agenda_planning.py) |
| Gestionar objetivos y tareas | [analytics_goals_page](../frontend/lib/features/goals/pages/analytics_goals_page.dart) | [ruta](../backend/app/api/routes/goals.py) · [servicio](../backend/app/services/goals.py) | goals, goal_tasks | [test_goals](../backend/tests/integration/test_goals.py) |
| Marcar un hábito | [mis_habitos_page](../frontend/lib/features/habits/pages/mis_habitos_page.dart) | [ruta](../backend/app/api/routes/habits.py) · [servicio](../backend/app/services/habits.py) | habits, habit_completions | [test_habits](../backend/tests/integration/test_habits.py) |
| Finalizar sesión de enfoque | [focus_timer_page](../frontend/lib/features/focus/pages/focus_timer_page.dart) | [ruta](../backend/app/api/routes/focus.py) · [servicio](../backend/app/services/focus.py) | focus_sessions, focus_events | [test_focus_session_finish](../backend/tests/integration/test_focus_session_finish.py) |
| Registrar ejercicio de pausa | [pause_catalog_page](../frontend/lib/features/pause/pages/pause_catalog_page.dart) | [ruta](../backend/app/api/routes/exercise_executions.py) · [servicio](../backend/app/services/exercise_executions.py) | exercise_executions | [test_exercise_executions](../backend/tests/test_exercise_executions.py) |
| Responder a una intervención | [analytics_interventions_page](../frontend/lib/features/messages_interventions/pages/analytics_interventions_page.dart) | [ruta](../backend/app/api/routes/interventions.py) · [servicio](../backend/app/services/interventions.py) | interventions, intervention_response_events | [test_intervention_state](../backend/tests/test_intervention_state.py) |
| Consultar ánimo y energía | [analytics_wellbeing_page](../frontend/lib/features/wellbeing/pages/analytics_wellbeing_page.dart) | [ruta](../backend/app/api/routes/wellbeing.py) · [servicio](../backend/app/services/wellbeing.py) | wellbeing_check_ins | [test_wellbeing](../backend/tests/integration/test_wellbeing.py) |
| Consultar informe de tiempos | [analytics_times_page](../frontend/lib/features/analytics/pages/analytics_times_page.dart) | [ruta](../backend/app/api/routes/analytics.py) · [servicio](../backend/app/services/analytics.py) | focus_sessions, usage_metrics | [test_analytics](../backend/tests/integration/test_analytics.py) |
| Retirar consentimiento | [api_settings_page](../frontend/lib/features/profile/pages/api_settings_page.dart) | [ruta](../backend/app/api/routes/privacy.py) · [servicio](../backend/app/services/consents.py) | consent_events | [test_consent_versioning](../backend/tests/test_consent_versioning.py) |

## Perfil: permisos y datos personales

- **Permisos:** Perfil → Permisos. [Pantalla](../frontend/lib/features/profile/pages/privacy_page.dart), [tarjetas Android](../frontend/lib/features/profile/widgets/privacy/profile_privacy_widgets.dart) y opciones de datos compartidas con onboarding. Consulta el estado del teléfono, abre Ajustes y vuelve a consultar al regresar. Las autorizaciones se guardan por separado mediante `privacy/consents` y `privacy/consent-events`. No incluye calendario ni controles de datos.
- **Datos y privacidad:** Perfil → Datos y privacidad. [Pantalla y destinos](../frontend/lib/features/profile/pages/profile_data_page.dart): consulta, pausa de captura de uso, descarga JSON y eliminación del perfil completo. Descargar no elimina ni cambia autorizaciones; eliminar conserva la confirmación y recuperación existentes. La pausa no promete detener otros registros ni borrar datos previos.
- **Lo que Eunora conoce:** el [resumen y detalle por categoría](../frontend/lib/features/profile/pages/data_page.dart) usa la lectura de exportación del perfil y sus datos locales. No inventa patrones ni cantidades. Los textos personales permanecen en el teléfono. Errores e invalidación de sesión limpian la vista; Atrás vuelve a las categorías. La copia descargable ofrece información adicional al resumen.
- **Aceptación:** [pruebas de navegación y privacidad](../frontend/test/features/profile/profile_privacy_navigation_test.dart), [regresión de preferencias](../frontend/test/features/profile/profile_api_preferences_test.dart) y [protección de exportación/borrado](../frontend/test/core/privacy_p17_test.dart). Comprobación visual con navegador de 393×852 y 320×640, datos de prueba aislados; Android físico pendiente.
- **Pendiente de decisión:** borrar registros conservando el perfil. El botón actual dice expresamente «Eliminar perfil y datos»; no se cambió el backend.

## Infraestructura de datos y pruebas

- [AppDependencies](../frontend/lib/app/app_dependencies.dart) elige API o demo. Los adaptadores HTTP están en [core/api](../frontend/lib/core/api). Las siete implementaciones demo trasladadas viven en `features/<área>/data/demo/`. El contenido local del teléfono se administra en [local_content.dart](../frontend/lib/core/api/local_content.dart).
- [El cargador demo](../backend/scripts/demo/seed_demo_account.py) escribe datos ficticios en la base local designada solo cuando se invoca. [Las pruebas de integración](../backend/tests/integration) tienen su propia base efímera. Los dobles y escenarios de interfaz están en [frontend/test](../frontend/test).
- [Detección](../backend/app/services/detection.py) selecciona la estrategia de intervención. [Random Forest](../backend/app/services/random_forest.py) implementa el adaptador del modelo.
- [La captura Android](../frontend/android/app/src/main) y [su adaptador Flutter](../frontend/lib/core/usage) requieren comprobación en dispositivo. Permisos y notificaciones tienen pruebas nativas en el árbol Android.
- [Inventario HTTP](../backend/docs/api-inventory.md) y [migraciones](../backend/alembic/versions) detallan contratos y esquema. Las verificaciones de extremo a extremo realizadas están en [el registro](REFACTOR-STATUS.md).

## Pausas conscientes · PAU01

Desde el catálogo, cada una de las diez pausas explica sus pasos la primera vez en ese dispositivo. El botón de ayuda permite volver a leerlos durante el ejercicio. Al completarlo aparece «Pausa terminada»: la persona puede valorar su utilidad o salir sin valorar. Una salida anticipada de un ejercicio iniciado queda como abandono. [Flujo de registro](../frontend/lib/features/pause/widgets/pause_recording.dart) · [Ayuda y cierre](../frontend/lib/features/pause/widgets/pause_guidance.dart).
