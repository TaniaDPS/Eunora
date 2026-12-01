# Ajuste de contenido dinámico · Enfoque 02.2–02.4

## Problema

02.2 utilizaba `designHeight: 800 + 28 + _extraTaskHeight(...)`, una altura aproximada que no incluía texto libre de recomendación, mensajes o escalado de fuente de Android. 02.3 y 02.4 usaban una región fija de 90 px para objetivo/tarea, con lista expandida, avisos y botones ubicados por coordenadas absolutas.

## Cambios

- Se incorpora `FocusIntrinsicCanvasViewport` en el archivo del viewport existente. Mantiene el diseño ancho 360, escala uniforme y altura **derivada del contenido renderizado**, con scroll vertical y ancho máximo en pantallas grandes.
- 02.2 mantiene la cabecera y presets del frame de Figma en un bloque de altura conocida. El resto es una columna cuyo alto lo determinan recomendación, notificaciones, tareas y mensaje. Ya no hay fórmula global de alto basada en cantidad de tareas.
- Las tareas de 02.2 se dibujan con filas que admiten varias líneas y tooltip; una lista grande hace que el contenedor crezca y la página se desplace.
- `FocusTaskList` (02.3/02.4) utiliza una altura mínima por fila, muestra el texto completo en varias líneas (incluso con escala de fuente grande) y mantiene el desplazamiento dentro de su panel.
- El banner de mensaje deja de tener altura máxima fija: el texto y botón Editar se disponen en una fila adaptable y conservan una altura mínima visual.
- 02.3 y 02.4 mantienen la posición de cabecera, ilustración y reloj, pero su mitad inferior usa `Column`, `ConstrainedBox(minHeight: 90)` y filas flexibles para desplazar todo lo posterior cuando un título o la escala de fuente necesita más altura.
- `FocusActivityTaskSection` puede ocupar varias líneas en layouts sin altura máxima y usa una línea con tooltip cuando un consumidor antiguo todavía le impone un alto fijo.
- No se cambia la lógica de temporizador, pausa, descansos, rutas o persistencia ni las ubicaciones relativas de las acciones en la composición de Figma.

## Limitaciones

Es una mejora importante pero no certifica responsividad universal. El encabezado de las pantallas continúa con posiciones de Figma; la tarea actual en 02.3/02.4 sigue resumida en una línea con tooltip para leer el texto completo. Las listas desplegables del reloj y descanso conservan un viewport interno desplazable. Realizar validación visual en emuladores y teléfono real.

## Pruebas

`test/features/focus/focus_intrinsic_responsiveness_test.dart` verifica: texto extenso, 12 tareas, escala 1.6, tamaños 320×640 y 360×800, altura y orden de secciones, nueva duración personalizada, acción «Ver más» y accesibilidad de los botones inferiores.

Ejecutar:

```powershell
dart format lib/features/focus/prepare_focus_page.dart lib/features/focus/focus_timer_page.dart lib/features/focus/focus_break_page.dart lib/features/focus/presentation/focus_canvas_viewport.dart lib/features/focus/presentation/focus_activity_task_section.dart lib/features/focus/presentation/focus_task_list.dart test/features/focus/focus_intrinsic_responsiveness_test.dart
flutter test test/features/focus/focus_intrinsic_responsiveness_test.dart --reporter expanded
flutter analyze
flutter test
flutter build apk --debug
```

No se ha ejecutado Flutter en el entorno en que se generó este parche; los resultados locales y el CI deben verificarse antes del merge.
