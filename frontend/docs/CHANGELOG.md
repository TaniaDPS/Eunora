# Registro de cambios — Eunora Flutter

## 2026-10-31 — Corrección de navegación entre pantallas de Analítica

### Conexiones corregidas

- 03.6 **Mis mensajes → Ver todos** ahora abre 03.12 `EunoraAnalyticsMessagesPage` y utiliza la instancia compartida de `MessagesInterventionsRepository`.
- 03.12 incorpora el botón **Crear mensaje**, que abre 03.13. Guardar o editar devuelve a 03.12 y actualiza la lista.
- 03.6 **Intervenciones → Ver todas** ahora abre 03.14 `EunoraAnalyticsInterventionsPage`.
- La tarjeta de Intervenciones también abre 03.14; tocar un registro abre 03.15 y volver regresa a 03.14.
- Inicio y Progreso propagan `GoalsRepository` a 03.10 para que 03.11 pueda asociar un hábito a un objetivo.
- La barra inferior se centraliza en `EunoraShell`: primero cierra rutas secundarias y después cambia de sección. Tocar la pestaña ya seleccionada desde una pantalla hija vuelve a la raíz de esa sección.

### Correcciones técnicas

- Se corrige `_reload()` de 03.14: se elimina `await` fuera de una función `async`.
- Se añade la implementación que faltaba de `_createButton()` en 03.12.
- Se agregan pruebas de navegación para los flujos 03.6 → 03.12 → 03.13, 03.6 → 03.14 → 03.15, 03.10 → 03.11 y el retorno por la barra inferior.

### Archivos incluidos en el paquete

- `lib/main.dart`
- `lib/features/analytics/analytics_page.dart`
- `lib/features/analytics/analytics_progress_page.dart`
- `lib/features/analytics/analytics_messages_page.dart`
- `lib/features/analytics/analytics_interventions_page.dart`
- `test/features/analytics/analytics_navigation_routes_test.dart`
- `docs/ARQUITECTURA.md`, `docs/NAVEGACION.md`, `docs/PENDIENTES.md` y `docs/README.md`

**Validación:** el paquete se revisó estáticamente contra la rama indicada. En este entorno no está instalado Flutter/Dart SDK; por tanto, `flutter analyze` y `flutter test` deben ejecutarse localmente después de copiar los archivos.

---

## 2026-10-31 — 03.12 a 03.15 · Mensajes e intervenciones

**Referencia visual:** Figma `02 · App Screens / 03 · Estadísticas`:
- 03.12 `Mis mensajes` (`217:2699`).
- 03.13 `Crear mensaje` (`220:2801`).
- 03.14 `Intervenciones` (`209:11`).
- 03.15 `Detalle de intervención` (`227:7`).

### Archivos de la entrega original

- `lib/features/analytics/domain/messages_interventions.dart`
- `lib/features/analytics/data/demo_messages_interventions_repository.dart`
- `lib/features/analytics/data/empty_messages_interventions_repository.dart`
- `lib/features/analytics/analytics_messages_page.dart`
- `lib/features/analytics/analytics_message_editor_page.dart`
- `lib/features/analytics/analytics_interventions_page.dart`
- `lib/features/analytics/analytics_intervention_detail_page.dart`

### Datos y límites

- `AppDependencies` inyecta una instancia compartida de `MessagesInterventionsRepository`.
- Demo mode utiliza ejemplos visuales de Figma; empty mode devuelve listas vacías.
- El guardado actual es en memoria; no representa persistencia real ni conexión con el backend.
- No se modifican endpoints FastAPI.

---

## 2026-10-26 — 02.2 Preparar sesión de enfoque

- Añadida la pantalla `lib/features/focus/prepare_focus_page.dart`, accesible desde 02.1.
- La actividad seleccionada se identifica por `AgendaActivity.id`.
- Las tareas se muestran desde `FocusPreparation.steps`; sin tareas se presenta estado vacío.
- El mensaje personal se edita a través del repositorio de demo, en memoria.
- La preferencia de silenciar notificaciones es solo demostrativa: no activa No molestar ni altera permisos Android.

## Entregas previas — inventario resumido

- **01 Inicio / Mi día:** tarjetas, agenda, métricas y navegación.
- **02.1 Elegir actividad:** selección desde el repositorio compartido con Inicio.
- **Navegación compartida:** iconos reutilizables en `assets/images/shared`.
