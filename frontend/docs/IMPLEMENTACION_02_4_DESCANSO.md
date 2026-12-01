# 02.4 · Enfoque · Descanso entre bloques (MVP Flutter)

Referencia visual: Figma nodo `1:175`. La implementación usa un reloj local, sin API.

## Flujo vigente

1. Al completar un bloque de 02.3, se contabilizan una sola vez sus minutos y el bloque terminado.
2. Si el plan tiene descanso > 0, 02.3 abre 02.4 conservando el mismo `FocusSessionPlan` y `FocusSessionProgress`. Con descanso de cero se omite 02.4.
3. En 02.4 el usuario puede pausar y reanudar, omitir el descanso o terminar por hoy (con confirmación).
4. Al vencer el descanso NO comienza otro bloque automáticamente: se muestran **Otro bloque** y **Ver resumen**, y la pantalla espera la elección.
5. **Otro bloque** devuelve `FocusBreakResult.nextBlock` a 02.3; **Ver resumen** devuelve `FocusBreakResult.finish` para abrir 02.5. Saltar el descanso equivale a solicitar otro bloque.
6. Si se cancela «Terminar por hoy», se conserva la pantalla y se reanuda el descanso si estaba corriendo antes de la confirmación.

El objetivo, mensaje y tareas se mantienen entre 02.3 y 02.4. El listado de tareas expande y prioriza pendientes; las completadas se muestran con check.

## Adaptación de pantalla

`FocusCanvasViewport` conserva las proporciones del diseño 360×800 sin estirar verticalmente en dispositivos altos; permite scroll cuando no cabe. `FocusActivityTaskSection` y `FocusCurrentTaskRow` distribuyen los textos y botones sin superposición. Esto no sustituye una migración posterior a layouts completamente intrínsecos para todos los niveles de accesibilidad y escalado de texto.

## Archivos principales

- `lib/features/focus/focus_break_page.dart`
- `lib/features/focus/focus_timer_page.dart`
- `lib/features/focus/presentation/focus_timer_controller.dart`
- `lib/features/focus/presentation/focus_ring_painter.dart`
- `test/features/focus/focus_break_test.dart`

Los recursos PNG/SVG están versionados en `assets/images/enfoque/`. No es necesario descargar enlaces temporales para ejecutar la aplicación.

## Limitaciones

Las sesiones y tareas no se sincronizan con FastAPI ni PostgreSQL. El ajuste de «silenciar avisos» no modifica todavía las notificaciones de Android. La persistencia, métricas y pruebas de accesibilidad del producto completo siguen pendientes.
