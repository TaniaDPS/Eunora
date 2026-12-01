# 02.5 · Enfoque · Resultado (MVP Flutter)

Diseño: Figma nodo `1:125`. La pantalla resume una sesión local; todavía no existe persistencia del ciclo en FastAPI/PostgreSQL.

## Navegación vigente

1. 02.2 prepara `FocusSessionPlan` con actividad, duraciones y mensaje.
2. 02.3 mide el enfoque y registra cada bloque una sola vez en `FocusSessionProgress`.
3. Si termina un bloque y existe descanso, se abre 02.4. Al concluir el descanso, el usuario decide **Otro bloque** o **Ver resumen**. NO se encadenan bloques automáticamente.
4. Finalizar anticipadamente 02.3 cuenta el tiempo empleado, pero no suma un bloque completo.
5. 02.5 muestra bloques completos, minutos reales acumulados, tareas realizadas y porcentaje calculado por tareas marcadas.
6. Marcar/desmarcar una tarea actualiza `FocusTaskCompletionStore` para esa actividad. Se conserva mientras vive el proceso de la aplicación, también entre nuevas sesiones de la misma actividad.
7. **Continuar con otro bloque** inicia 02.3 conservando `FocusSessionProgress` del ciclo actual.
8. **Terminar por hoy**, la flecha superior y **Atrás de Android** llevan a la vista principal de Enfoque, sin volver a una pantalla de sesión obsoleta.

## Estado temporal de tareas y sesiones

- **Tareas de una actividad:** `InMemoryFocusTaskCompletionStore` comparte las marcas por identificador de actividad y de tarea entre sesiones mientras el proceso de Eunora siga vivo. En una nueva sesión de la misma actividad se mantienen las tareas completadas y se priorizan las pendientes.
- **Enfoque libre:** no dispone de una actividad identificada para compartir las marcas; el estado de las tareas, si las hubiera, pertenece al `FocusSessionProgress` local.
- **Minutos y bloques:** se acumulan en `FocusSessionProgress` durante un mismo ciclo. Una sesión nueva comienza sus propios contadores; no hereda los de una sesión anterior.
- **Persistencia definitiva:** no existe todavía. Al reiniciar o cerrar el proceso de la app se pierde el almacenamiento en memoria. No se envían estos datos al backend ni se almacenan en PostgreSQL.

## Adaptación visual

`FocusCanvasViewport` conserva la relación de aspecto del lienzo y mantiene la barra de navegación como componente nativo en vez de estirarla. Los títulos largos se truncan con puntos suspensivos y disponen de Tooltip cuando corresponde. El contenido de tareas de **02.5** es desplazable dentro de su sección.

En **02.3 y 02.4**, el widget compartido `FocusTaskList` usa filas de altura variable: muestra el texto completo en varias líneas y conserva el icono y estado de cada tarea, incluso con el tamaño de letra ampliado. La lista continúa desplazándose dentro de su panel; el título de la *tarea actual* puede seguir abreviándose cuando el espacio disponible es reducido.

## Archivos y pruebas

- `domain/focus_session_progress.dart`: acumulación local de enfoque y estado de tareas.
- `domain/focus_task_completion_store.dart` y `data/in_memory_focus_task_completion_store.dart`: contrato y almacenamiento temporal por actividad.
- `focus_result_page.dart`: resumen, marcas y navegación.
- `focus_timer_page.dart`: registro y transición al resumen.
- `presentation/focus_task_list.dart`: visualización adaptable de las tareas en 02.3 y 02.4.
- `test/features/focus/focus_result_test.dart`: cálculos y navegación.
- `test/features/focus/focus_review_regressions_test.dart`: regresiones del PR.
- `test/features/focus/focus_task_list_responsiveness_test.dart`: texto largo, escala de fuente ampliada, scroll y tachado.

## Fuera del alcance

Los valores representan solo el ciclo local, no indicadores persistidos del usuario. No hay integración con Android No molestar, objetivos persistentes, analítica, IA, historial ni autorización del backend. Los recursos visuales PNG/SVG del resultado se versionan en el repositorio.
