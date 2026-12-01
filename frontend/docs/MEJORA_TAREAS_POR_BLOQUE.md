# Mejora de tareas entre bloques (02.3, 02.4 y 02.5)

## Regla implementada
- En 02.5 la persona marca y desmarca las tareas que realizó.
- El estado de cada tarea se mantiene dentro de **la sesión local actual** en `FocusSessionProgress`, identificado por el `FocusStep.id`.
- Al pulsar «Continuar con otro bloque», 02.3 muestra como tarea principal la **primera pendiente**.
- «Ver más» presenta primero las pendientes y luego las completadas, con un icono de check y texto tachado.
- 02.4 utiliza el mismo estado y orden que 02.3, gracias a `FocusTaskList`.
- Si todas están marcadas, el encabezado indica «Todas las tareas completadas» y las tareas siguen consultables.
- Si se desmarca una en 02.5, vuelve al grupo pendiente. No se pierden los bloques ni los minutos registrados.

## Responsabilidades
- `domain/focus_session_progress.dart`: almacena progreso y expone listas derivadas.
- `presentation/focus_task_list.dart`: widget compartido para estados pendientes/completados; no modifica el progreso.
- `focus_timer_page.dart` (02.3): utiliza el progreso existente durante los siguientes bloques.
- `focus_break_page.dart` (02.4): recibe el progreso para reflejar las tareas actualizadas.
- `focus_result_page.dart` (02.5): sigue siendo la única pantalla donde se marcan tareas.

## Alcance
- No hay almacenamiento persistente ni sincronización con FastAPI; al terminar la sesión, el progreso local se descarta.
- No se modificó el ciclo de descanso / siguiente bloque / resumen acordado anteriormente.
- No se eliminan las tareas realizadas: se distinguen visualmente para evitar confusiones.

## Comprobación recomendada
1. Iniciar 02.3 con una actividad que tenga varias tareas.
2. Finalizar bloque y mostrar 02.5; marcar la primera y la segunda.
3. Continuar con otro bloque: comprobar que ahora la tarea principal es la tercera.
4. Abrir «Ver más»: comprobar pendientes primero y realizadas tachadas.
5. Terminar otro bloque, desmarcar una tarea en 02.5 y continuar; confirmar que reaparece como pendiente.
6. Marcar todas y continuar; confirmar «Todas las tareas completadas».
7. Ejecutar `flutter analyze` y `flutter test` en el repositorio completo.
