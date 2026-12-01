# Procedencia verificada

- Excluido: backend/.env.example
- Excluido: backend/docs/postman/validation.json
- backend: C:/eunora-backend/bienestar-digital-backend en 00c924ddef02677f6dfe3fccf7b4e2e5fb5a888d. 298 archivos importados.
- Excluido: frontend/linux/flutter/generated_plugin_registrant.cc
- Excluido: frontend/linux/flutter/generated_plugin_registrant.h
- Excluido: frontend/linux/flutter/generated_plugins.cmake
- Excluido: frontend/macos/Flutter/GeneratedPluginRegistrant.swift
- Excluido: frontend/windows/flutter/generated_plugin_registrant.cc
- Excluido: frontend/windows/flutter/generated_plugin_registrant.h
- Excluido: frontend/windows/flutter/generated_plugins.cmake
- frontend: C:/Users/perse/.traycer/epics/5823d147-8566-4f5a-a062-0ff8f1167128/scratch/frontend-analysis en a577e9943b637149c04ca9119cb7b5a219f5895b. 615 archivos importados.

## Diferencias en backend antes de la revisión

Verificado por identificador Git de contenido: 291 archivos importados conservan los mismos bytes, incluidos los traslados sin edición. Archivos trasladados o editados:

- `backend/.github/workflows/backend-ci.yml` → `.github/workflows/backend-ci.yml`
- `backend/Dockerfile`
- `backend/docs/demo-account.md`
- `backend/scripts/seed_demo_account.py` → `backend/scripts/demo/seed_demo_account.py`
- `backend/scripts/start_frontend.ps1`
- `backend/tests/integration/conftest.py`
- `backend/tests/integration/test_demo_account.py`

## Diferencias en frontend antes de la revisión

Verificado por identificador Git de contenido: 568 archivos importados conservan los mismos bytes, incluidos los traslados sin edición. Archivos trasladados o editados:

- `frontend/.github/workflows/flutter-ci.yml` → `.github/workflows/flutter-ci.yml`
- `frontend/README.md`
- `frontend/lib/app/app_dependencies.dart`
- `frontend/lib/core/config/app_config.dart`
- `frontend/lib/features/analytics/analytics.dart`
- `frontend/lib/features/analytics/data/demo_analytics_repository.dart` → `frontend/lib/features/analytics/data/demo/demo_analytics_repository.dart`
- `frontend/lib/features/analytics/pages/analytics_page.dart`
- `frontend/lib/features/analytics/pages/analytics_times_page.dart`
- `frontend/lib/features/focus/data/demo_focus_preparation_repository.dart` → `frontend/lib/features/focus/data/demo/demo_focus_preparation_repository.dart`
- `frontend/lib/features/focus/focus.dart`
- `frontend/lib/features/goals/data/demo_progress_repository.dart` → `frontend/lib/features/goals/data/demo/demo_progress_repository.dart`
- `frontend/lib/features/goals/data/goals_backed_progress_repository.dart`
- `frontend/lib/features/goals/goals.dart`
- `frontend/lib/features/goals/pages/analytics_progress_page.dart`
- `frontend/lib/features/habits/data/demo_habit_repository.dart` → `frontend/lib/features/habits/data/demo/demo_habit_repository.dart`
- `frontend/lib/features/habits/habits.dart`
- `frontend/lib/features/home/data/demo_home_repository.dart` → `frontend/lib/features/home/data/demo/demo_home_repository.dart`
- `frontend/lib/features/home/home.dart`
- `frontend/lib/features/messages_interventions/data/demo_messages_interventions_repository.dart` → `frontend/lib/features/messages_interventions/data/demo/demo_messages_interventions_repository.dart`
- `frontend/lib/features/messages_interventions/messages_interventions.dart`
- `frontend/lib/features/wellbeing/data/demo_wellbeing_repository.dart` → `frontend/lib/features/wellbeing/data/demo/demo_wellbeing_repository.dart`
- `frontend/lib/features/wellbeing/pages/analytics_wellbeing_page.dart`
- `frontend/lib/features/wellbeing/wellbeing.dart`
- `frontend/test/features/analytics/analytics_goals_shared_test.dart`
- `frontend/test/features/analytics/analytics_navigation_routes_test.dart`
- `frontend/test/features/analytics/analytics_page_test.dart`
- `frontend/test/features/analytics/habits_home_sync_test.dart`
- `frontend/test/features/analytics/message_goal_selector_cancel_test.dart`
- `frontend/test/features/analytics/pr4_navigation_and_deleted_goal_test.dart`
- `frontend/test/features/analytics/pr4_preventive_repository_test.dart`
- `frontend/test/features/focus/focus_api_flow_test.dart`
- `frontend/test/features/focus/focus_controls_test.dart`
- `frontend/test/features/focus/focus_end_to_end_navigation_test.dart`
- `frontend/test/features/focus/focus_live_selection_test.dart`
- `frontend/test/features/focus/focus_models_test.dart`
- `frontend/test/features/focus/focus_navigation_test.dart`
- `frontend/test/features/focus/focus_preparation_models_test.dart`
- `frontend/test/features/focus/focus_review_regressions_test.dart`
- `frontend/test/features/focus/focus_task_shared_progress_test.dart`
- `frontend/test/features/focus/focus_timer_navigation_test.dart`
- `frontend/test/features/focus/prepare_focus_navigation_test.dart`
- `frontend/test/features/home/intention_dependencies_regression_test.dart`
- `frontend/test/features/home/mi_intencion_page_test.dart`
- `frontend/test/features/home/mood_energy_live_sync_test.dart`
- `frontend/test/features/onboarding/anonymous_session_flow_test.dart`
- `frontend/test/integration/demo_account_live_test.dart`
- `frontend/test/widget_test.dart`

## Revisión de duplicados y cambios posteriores

**Verificado en revisión independiente:** se compararon por contenido los archivos versionables Dart, Python y Kotlin de más de 100 bytes dentro de cada componente. Se encontraron cero pares idénticos. La comparación por bytes no evalúa equivalencia de comportamiento. Se conservaron los adaptadores API, demo y vacío porque entregan fuentes distintas, y las rutas, servicios y modelos existentes porque delimitan HTTP, reglas y persistencia. El detalle y los límites están en [la revisión](reviews/independent-review.md).

Después de la fotografía inicial se modificaron las expectativas de texto y el desplazamiento en dos pruebas de enfoque, la composición de los destinos de Analítica/Tiempos/Bienestar, el ejecutor local y los puntos de entrada de seed, pytest y Flutter live. Se actualizaron CI, Dockerfile, los README y el mapa. Las historias 04–06 registran el seguimiento. Los conteos de hashes anteriores corresponden al primer traspaso.

La primera corrida Flutter terminó mientras se editaba la configuración local; la primera suite backend íntegra ya incluía aislamiento. La revisión cotejó con Git las tres pruebas de enfoque y sus pantallas. El origen funcional exacto de todos los demás comportamientos queda fuera de esa comparación.

## Corrección puntual de la sonda local

La historia 07 corresponde a la adenda de revisión. Los cambios ejecutables se limitan a `scripts/browser_smoke.py` y `scripts/test_smoke_probe.py`. Ambas consultas de arranque usan un opener directo que rechaza redirecciones. El smoke regeneró su captura habitual.
