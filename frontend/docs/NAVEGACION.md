# Mapa de navegación — Eunora Flutter

Rama revisada: `dev/facundo`  
Commit de referencia: `812de0bb6394fdf855ee3d160e0c94282d40ed2d`  
Fecha de revisión: 31-10-2026

## Inicio y navegación principal

| Origen | Control | Destino |
|---|---|---|
| Barra inferior | Inicio | `EunoraHomePage` |
| Barra inferior | Enfoque | `EunoraFocusPage` |
| Barra inferior | Analítica | `EunoraAnalyticsPage` (03.1) |
| Inicio | Acceso a hábitos | `EunoraMisHabitosPage` (03.10) |
| Enfoque | Seleccionar actividad / usar tarea | `EunoraPrepareFocusPage` (02.2) |
| Preparar enfoque | Iniciar enfoque | Flujo de temporizador/pausa y resultado existente en la rama |

## Analítica

| Origen | Control | Destino |
|---|---|---|
| 03.1 Resumen | Pestaña Tiempos | `EunoraAnalyticsTimesPage` (03.2) |
| 03.1 Resumen | Pestaña Bienestar | `EunoraAnalyticsWellbeingPage` (03.3) |
| 03.1 Resumen | Pestaña Progreso | `EunoraAnalyticsProgressPage` (03.6) |
| 03.1 Resumen | Patrones / Ver todos | `EunoraAnalyticsPatternsPage` (03.4) |
| 03.3 Bienestar | Ver todos | `EunoraAnalyticsPatternsPage` (03.4) |
| 03.4 Patrones | Patrón de mejores horas de enfoque | `EunoraAnalyticsFocusPatternPage` |
| 03.6 Progreso | Mis objetivos / Ver todos | `EunoraAnalyticsGoalsPage` (03.8) |
| 03.6 Progreso | Mis hábitos / Ver todos | `EunoraMisHabitosPage` (03.10) |
| 03.6 Progreso | Intervenciones / Ver todas o tarjeta | `EunoraAnalyticsInterventionsPage` (03.14) |
| 03.6 Progreso | Mis mensajes / Ver todos | `EunoraAnalyticsMessagesPage` (03.12) |
| 03.6 Progreso | Más consejos | `EunoraAnalyticsAdvicePage` |
| 03.10 Mis hábitos | Agregar hábito | `EunoraAgregarHabitoPage` (03.11) |
| 03.12 Mis mensajes | Crear mensaje | `EunoraAnalyticsMessageEditorPage` (03.13) |
| 03.12 Mis mensajes | Editar mensaje | `EunoraAnalyticsMessageEditorPage` (03.13), con el mensaje seleccionado |
| 03.14 Intervenciones | Tocar un registro | `EunoraAnalyticsInterventionDetailPage` (03.15) |

## Comportamiento de regreso

- Las flechas de regreso usan `Navigator.maybePop()` o devuelven el resultado a la pantalla que abrió el flujo.
- Guardar 03.11 vuelve a 03.10 y recarga los hábitos.
- Guardar 03.13 vuelve a 03.12 y recarga los mensajes.
- Volver desde 03.15 regresa a 03.14; al actualizar una intervención, la lista se recarga.
- La barra inferior cierra las rutas hijas antes de cambiar Inicio/Enfoque/Analítica. Si se toca la pestaña actual desde una ruta hija, vuelve a la raíz de esa sección.

## Controles que siguen pendientes

No se redirigen botones a pantallas inventadas. En esta rama, Perfil aún muestra un aviso porque su pantalla no está implementada. En Tiempos, la selección de fechas personalizadas y el detalle individual de categorías muestran avisos de disponibilidad futura; no hay pantallas destino en el código revisado. La acción Repetir actividad de 03.15 no inicia el módulo de pausas 06.

## Pruebas de navegación añadidas

`test/features/analytics/analytics_navigation_routes_test.dart` comprueba:

1. 03.6 → 03.12 → 03.13 → 03.12.
2. 03.6 → 03.14 → 03.15 → 03.14.
3. 03.10 → 03.11.
4. Cambio de sección desde una ruta hija mediante la barra inferior.
