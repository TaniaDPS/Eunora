# Inventario generado de la API

Generado desde `app.main.app.openapi()`. No editar manualmente.
Regenerar: `python -m scripts.export_api_inventory`.
Comprobar sin escribir: `python -m scripts.export_api_inventory --check`.

Operaciones: **101**. Autenticación requerida: **93**. Públicas: **7**. Autenticación opcional: **1**.

Solo incluye operaciones publicadas en OpenAPI. `/metrics` es una ruta operativa
adicional con autenticación propia, excluida del esquema; documentación y rutas
automáticas del framework tampoco se cuentan como operaciones de producto.
Los estados HTTP son los declarados en el contrato, no resultados de ejecución.
Este inventario no acredita integración Android ni porcentaje de la aplicación.

| Método | Ruta | Autenticación | Estados HTTP | Operation ID |
| --- | --- | --- | --- | --- |
| GET | `/api/v1/agenda/conflicts` | Requerida | 200, 401, 404, 409, 422, 429, 503 | `conflicts_api_v1_agenda_conflicts_get` |
| GET | `/api/v1/agenda/day` | Requerida | 200, 401, 422 | `day_api_v1_agenda_day_get` |
| GET | `/api/v1/agenda/items` | Requerida | 200, 401, 422 | `list_items_api_v1_agenda_items_get` |
| POST | `/api/v1/agenda/items` | Requerida | 200, 201, 401, 403, 404, 409, 422, 429, 503 | `create_api_v1_agenda_items_post` |
| GET | `/api/v1/agenda/items/{agenda_item_id}` | Requerida | 200, 401, 404, 422 | `detail_api_v1_agenda_items__agenda_item_id__get` |
| PATCH | `/api/v1/agenda/items/{agenda_item_id}` | Requerida | 200, 401, 403, 404, 409, 422, 429, 503 | `patch_api_v1_agenda_items__agenda_item_id__patch` |
| DELETE | `/api/v1/agenda/items/{agenda_item_id}` | Requerida | 204, 401, 404, 409, 422, 429, 503 | `archive_api_v1_agenda_items__agenda_item_id__delete` |
| POST | `/api/v1/agenda/items/{agenda_item_id}/replace` | Requerida | 200, 201, 401, 403, 404, 409, 422, 429, 503 | `replace_api_v1_agenda_items__agenda_item_id__replace_post` |
| GET | `/api/v1/agenda/range` | Requerida | 200, 401, 422 | `calendar_range_api_v1_agenda_range_get` |
| POST | `/api/v1/agenda/replanning/apply` | Requerida | 200, 201, 401, 404, 409, 422, 429, 503 | `apply_api_v1_agenda_replanning_apply_post` |
| POST | `/api/v1/agenda/replanning/preview` | Requerida | 200, 401, 404, 409, 422, 429, 503 | `preview_api_v1_agenda_replanning_preview_post` |
| GET | `/api/v1/agenda/unscheduled` | Requerida | 200, 401, 422 | `unscheduled_api_v1_agenda_unscheduled_get` |
| GET | `/api/v1/analytics/report` | Requerida | 200, 401, 422 | `read_report_api_v1_analytics_report_get` |
| POST | `/api/v1/auth/email-verification/confirm` | Requerida | 200, 401, 409, 422, 429, 503 | `email_verification_confirm_api_v1_auth_email_verification_confirm_post` |
| POST | `/api/v1/auth/email-verification/request` | Requerida | 202, 401, 409, 422, 429, 503 | `email_verification_request_api_v1_auth_email_verification_request_post` |
| GET | `/api/v1/auth/email-verification/status` | Requerida | 200, 401, 409, 422, 429, 503 | `email_verification_status_api_v1_auth_email_verification_status_get` |
| POST | `/api/v1/auth/google` | Opcional | 200, 401, 409, 422, 429, 503 | `google_api_v1_auth_google_post` |
| POST | `/api/v1/auth/login` | Pública | 200, 401, 409, 422, 429, 503 | `login_api_v1_auth_login_post` |
| GET | `/api/v1/auth/me` | Requerida | 200, 401, 404, 429, 503 | `me_api_v1_auth_me_get` |
| POST | `/api/v1/auth/password-reset/confirm` | Pública | 200, 401, 409, 422, 429, 503 | `password_reset_confirm_api_v1_auth_password_reset_confirm_post` |
| POST | `/api/v1/auth/password-reset/request` | Pública | 202, 401, 409, 422, 429, 503 | `password_reset_request_api_v1_auth_password_reset_request_post` |
| POST | `/api/v1/auth/password-reset/verify` | Pública | 200, 401, 409, 422, 429, 503 | `password_reset_verify_api_v1_auth_password_reset_verify_post` |
| POST | `/api/v1/auth/register` | Requerida | 201, 401, 409, 422, 429, 503 | `register_api_v1_auth_register_post` |
| GET | `/api/v1/catalog/labels` | Requerida | 200, 401 | `labels_api_v1_catalog_labels_get` |
| GET | `/api/v1/exercise-executions` | Requerida | 200, 401, 422 | `history_api_v1_exercise_executions_get` |
| GET | `/api/v1/exercise-executions/{execution_id}` | Requerida | 200, 401, 404, 422 | `detail_api_v1_exercise_executions__execution_id__get` |
| PUT | `/api/v1/exercise-executions/{execution_id}` | Requerida | 201, 401, 404, 409, 422, 429, 503 | `start_api_v1_exercise_executions__execution_id__put` |
| PATCH | `/api/v1/exercise-executions/{execution_id}/finish` | Requerida | 200, 401, 404, 409, 422, 429, 503 | `finish_api_v1_exercise_executions__execution_id__finish_patch` |
| GET | `/api/v1/exercises` | Requerida | 200, 401 | `list_exercises_api_v1_exercises_get` |
| GET | `/api/v1/focus-sessions` | Requerida | 200, 401, 422 | `list_focus_sessions_api_v1_focus_sessions_get` |
| POST | `/api/v1/focus-sessions` | Requerida | 200, 201, 401, 404, 409, 422, 429, 503 | `start_focus_session_api_v1_focus_sessions_post` |
| GET | `/api/v1/focus-sessions/active` | Requerida | 200, 401, 404 | `get_active_focus_session_api_v1_focus_sessions_active_get` |
| GET | `/api/v1/focus-sessions/{focus_session_id}` | Requerida | 200, 401, 404, 422 | `get_focus_session_api_v1_focus_sessions__focus_session_id__get` |
| GET | `/api/v1/focus-sessions/{focus_session_id}/events` | Requerida | 200, 401, 404, 422 | `list_focus_events_api_v1_focus_sessions__focus_session_id__events_get` |
| POST | `/api/v1/focus-sessions/{focus_session_id}/events` | Requerida | 200, 201, 401, 404, 409, 422, 429, 503 | `add_focus_event_api_v1_focus_sessions__focus_session_id__events_post` |
| PATCH | `/api/v1/focus-sessions/{focus_session_id}/finish` | Requerida | 200, 401, 404, 409, 422 | `finish_focus_session_api_v1_focus_sessions__focus_session_id__finish_patch` |
| GET | `/api/v1/goals` | Requerida | 200, 401, 422 | `list_goals_api_v1_goals_get` |
| POST | `/api/v1/goals` | Requerida | 200, 201, 401, 403, 404, 409, 422, 429, 503 | `create_api_v1_goals_post` |
| GET | `/api/v1/goals/{goal_id}` | Requerida | 200, 401, 404, 422 | `get_goal_api_v1_goals__goal_id__get` |
| PATCH | `/api/v1/goals/{goal_id}` | Requerida | 200, 401, 403, 404, 409, 422, 429, 503 | `patch_goal_api_v1_goals__goal_id__patch` |
| DELETE | `/api/v1/goals/{goal_id}` | Requerida | 204, 401, 404, 409, 422, 429, 503 | `archive_api_v1_goals__goal_id__delete` |
| GET | `/api/v1/goals/{goal_id}/tasks` | Requerida | 200, 401, 404, 422 | `list_tasks_api_v1_goals__goal_id__tasks_get` |
| POST | `/api/v1/goals/{goal_id}/tasks` | Requerida | 200, 201, 401, 403, 404, 409, 422, 429, 503 | `create_task_api_v1_goals__goal_id__tasks_post` |
| GET | `/api/v1/goals/{goal_id}/tasks/{task_id}` | Requerida | 200, 401, 404, 422 | `get_task_api_v1_goals__goal_id__tasks__task_id__get` |
| PATCH | `/api/v1/goals/{goal_id}/tasks/{task_id}` | Requerida | 200, 401, 403, 404, 409, 422, 429, 503 | `patch_task_api_v1_goals__goal_id__tasks__task_id__patch` |
| DELETE | `/api/v1/goals/{goal_id}/tasks/{task_id}` | Requerida | 204, 401, 404, 409, 422, 429, 503 | `archive_task_api_v1_goals__goal_id__tasks__task_id__delete` |
| GET | `/api/v1/guiding-intentions` | Requerida | 200, 401, 422 | `list_history_api_v1_guiding_intentions_get` |
| POST | `/api/v1/guiding-intentions` | Requerida | 200, 201, 401, 404, 409, 422, 429, 503 | `activate_api_v1_guiding_intentions_post` |
| GET | `/api/v1/guiding-intentions/current` | Requerida | 200, 401, 404 | `get_current_api_v1_guiding_intentions_current_get` |
| GET | `/api/v1/habits` | Requerida | 200, 401, 422 | `list_habits_api_v1_habits_get` |
| POST | `/api/v1/habits` | Requerida | 200, 201, 401, 403, 404, 409, 422, 429, 503 | `create_api_v1_habits_post` |
| GET | `/api/v1/habits/daily-summary` | Requerida | 200, 401, 422 | `get_daily_summary_api_v1_habits_daily_summary_get` |
| GET | `/api/v1/habits/{habit_id}` | Requerida | 200, 401, 404, 422 | `get_habit_api_v1_habits__habit_id__get` |
| PATCH | `/api/v1/habits/{habit_id}` | Requerida | 200, 401, 403, 404, 409, 422, 429, 503 | `patch_habit_api_v1_habits__habit_id__patch` |
| DELETE | `/api/v1/habits/{habit_id}` | Requerida | 204, 401, 404, 409, 422, 429, 503 | `archive_api_v1_habits__habit_id__delete` |
| GET | `/api/v1/habits/{habit_id}/completions` | Requerida | 200, 401, 404, 422 | `completion_history_api_v1_habits__habit_id__completions_get` |
| POST | `/api/v1/habits/{habit_id}/completions` | Requerida | 200, 201, 401, 404, 409, 422, 429, 503 | `complete_api_v1_habits__habit_id__completions_post` |
| DELETE | `/api/v1/habits/{habit_id}/completions/{completed_on}` | Requerida | 204, 401, 404, 409, 422, 429, 503 | `uncomplete_api_v1_habits__habit_id__completions__completed_on__delete` |
| GET | `/api/v1/health` | Pública | 200 | `health_api_v1_health_get` |
| GET | `/api/v1/intentions` | Requerida | 200, 401, 422 | `list_intentions_api_v1_intentions_get` |
| POST | `/api/v1/intentions` | Requerida | 201, 401, 422 | `create_intention_api_v1_intentions_post` |
| GET | `/api/v1/intentions/{intention_id}` | Requerida | 200, 401, 404, 422 | `get_intention_api_v1_intentions__intention_id__get` |
| PATCH | `/api/v1/intentions/{intention_id}` | Requerida | 200, 401, 404, 422 | `update_intention_api_v1_intentions__intention_id__patch` |
| GET | `/api/v1/interventions` | Requerida | 200, 401, 422 | `list_interventions_api_v1_interventions_get` |
| POST | `/api/v1/interventions/requested` | Requerida | 201, 401, 403, 409, 422, 429, 503 | `request_intervention_api_v1_interventions_requested_post` |
| GET | `/api/v1/interventions/{intervention_id}` | Requerida | 200, 401, 404, 422 | `get_intervention_api_v1_interventions__intervention_id__get` |
| GET | `/api/v1/interventions/{intervention_id}/feedback` | Requerida | 200, 401, 404, 422 | `get_feedback_api_v1_interventions__intervention_id__feedback_get` |
| PUT | `/api/v1/interventions/{intervention_id}/feedback` | Requerida | 200, 401, 404, 422, 429, 503 | `save_feedback_api_v1_interventions__intervention_id__feedback_put` |
| GET | `/api/v1/interventions/{intervention_id}/responses` | Requerida | 200, 401, 404, 422 | `list_intervention_responses_api_v1_interventions__intervention_id__responses_get` |
| POST | `/api/v1/interventions/{intervention_id}/responses` | Requerida | 200, 401, 404, 409, 422, 429, 503 | `respond_to_intervention_api_v1_interventions__intervention_id__responses_post` |
| GET | `/api/v1/personal-messages` | Requerida | 200, 401, 422 | `list_messages_api_v1_personal_messages_get` |
| POST | `/api/v1/personal-messages` | Requerida | 201, 401, 404, 409, 422, 429, 503 | `create_api_v1_personal_messages_post` |
| GET | `/api/v1/personal-messages/{message_id}` | Requerida | 200, 401, 404, 422 | `detail_api_v1_personal_messages__message_id__get` |
| PATCH | `/api/v1/personal-messages/{message_id}` | Requerida | 200, 401, 404, 409, 422, 429, 503 | `patch_api_v1_personal_messages__message_id__patch` |
| DELETE | `/api/v1/personal-messages/{message_id}` | Requerida | 204, 401, 404, 409, 422, 429, 503 | `delete_api_v1_personal_messages__message_id__delete` |
| GET | `/api/v1/privacy/consent-events` | Requerida | 200, 401, 422 | `list_consent_events_api_v1_privacy_consent_events_get` |
| POST | `/api/v1/privacy/consent-events` | Requerida | 201, 401, 409, 422, 429, 503 | `record_consent_event_api_v1_privacy_consent_events_post` |
| GET | `/api/v1/privacy/consents` | Requerida | 200, 401 | `get_consent_states_api_v1_privacy_consents_get` |
| GET | `/api/v1/privacy/deletion-receipt` | Requerida | 200, 401, 404, 422 | `recover_deletion_api_v1_privacy_deletion_receipt_get` |
| GET | `/api/v1/profiles/me` | Requerida | 200, 401 | `get_profile_api_v1_profiles_me_get` |
| DELETE | `/api/v1/profiles/me` | Requerida | 200, 401, 404, 409, 422 | `delete_profile_api_v1_profiles_me_delete` |
| PUT | `/api/v1/profiles/me/display-name` | Requerida | 200, 401, 403, 422 | `update_display_name_api_v1_profiles_me_display_name_put` |
| GET | `/api/v1/profiles/me/export` | Requerida | 200, 401, 404, 413 | `personal_export_api_v1_profiles_me_export_get` |
| PUT | `/api/v1/profiles/me/improvement-areas` | Requerida | 200, 401, 422 | `update_improvement_areas_api_v1_profiles_me_improvement_areas_put` |
| GET | `/api/v1/profiles/me/intervention-preferences` | Requerida | 200, 401, 404, 422 | `get_preferences_api_v1_profiles_me_intervention_preferences_get` |
| PUT | `/api/v1/profiles/me/intervention-preferences` | Requerida | 200, 401, 422 | `update_preferences_api_v1_profiles_me_intervention_preferences_put` |
| PATCH | `/api/v1/profiles/me/intervention-preferences` | Requerida | 200, 401, 404, 409, 422 | `patch_preferences_api_v1_profiles_me_intervention_preferences_patch` |
| GET | `/api/v1/ready` | Pública | 200, 503 | `readiness_api_v1_ready_get` |
| POST | `/api/v1/sessions/anonymous` | Pública | 200, 201, 409, 422, 429, 503 | `create_session_api_v1_sessions_anonymous_post` |
| GET | `/api/v1/sessions/me` | Requerida | 200, 401 | `recover_session_api_v1_sessions_me_get` |
| DELETE | `/api/v1/sessions/me` | Requerida | 204, 401 | `revoke_session_api_v1_sessions_me_delete` |
| POST | `/api/v1/sessions/me/rotate` | Requerida | 200, 401, 409, 422, 429, 503 | `rotate_session_api_v1_sessions_me_rotate_post` |
| GET | `/api/v1/summaries/weekly` | Requerida | 200, 401 | `weekly_summary_api_v1_summaries_weekly_get` |
| POST | `/api/v1/support/context` | Requerida | 200, 401, 404, 409, 422 | `context_api_v1_support_context_post` |
| GET | `/api/v1/usage-metrics` | Requerida | 200, 401, 422 | `list_usage_metrics_api_v1_usage_metrics_get` |
| POST | `/api/v1/usage-metrics` | Requerida | 200, 201, 401, 403, 404, 409, 422, 429, 503 | `record_usage_metric_api_v1_usage_metrics_post` |
| GET | `/api/v1/wellbeing-check-ins` | Requerida | 200, 401, 422 | `history_api_v1_wellbeing_check_ins_get` |
| GET | `/api/v1/wellbeing-check-ins/export` | Requerida | 200, 401, 422 | `export_api_v1_wellbeing_check_ins_export_get` |
| GET | `/api/v1/wellbeing-check-ins/{check_in_id}` | Requerida | 200, 401, 404, 422 | `detail_api_v1_wellbeing_check_ins__check_in_id__get` |
| PUT | `/api/v1/wellbeing-check-ins/{check_in_id}` | Requerida | 201, 401, 403, 404, 409, 422, 429, 503 | `create_api_v1_wellbeing_check_ins__check_in_id__put` |
| DELETE | `/api/v1/wellbeing-check-ins/{check_in_id}` | Requerida | 204, 401, 404, 422, 429, 503 | `remove_api_v1_wellbeing_check_ins__check_in_id__delete` |
