# Coherencia de tareas entre nuevas sesiones de enfoque (MVP)

## Situación corregida
Al terminar una sesión y abrir otra con la misma actividad, 02.2 volvía a mostrar
las tareas como si ninguna se hubiera hecho. El objeto `FocusSessionProgress`
vivía exclusivamente dentro de un ciclo 02.3–02.5.

## Comportamiento
- 02.5 marca y desmarca tareas y actualiza el estado compartido por actividad y paso.
- 02.2, al preparar una **nueva sesión** para la misma actividad, muestra
  primero las tareas pendientes y las completadas al final, con check y tachado.
- 02.3/02.4 utilizan ese estado al construir el siguiente `FocusSessionProgress`;
  el texto «Tarea en progreso» corresponde a la primera pendiente.
- El progreso de **tareas** se mantiene entre sesiones de la misma actividad;
  los **bloques y minutos** comienzan de nuevo en cada sesión independiente.
- No se marca automáticamente como completada una tarea por el mero hecho
  de haber realizado un bloque de enfoque. El usuario decide qué completó.
- El foco libre no comparte tareas entre sesiones.

## Estructura
`AppDependencies` crea un solo `InMemoryFocusTaskCompletionStore`; `main.dart`
lo pasa a `EunoraFocusPage`, que lo propaga a `EunoraPrepareFocusPage`.
En 02.2 se consulta para mostrar el estado, y al crear `FocusSessionProgress`
se le inyecta la misma referencia. 02.5 actualiza el almacén usando los ID
estables `activity.id` y `step.id`.

## Límite MVP
Este almacén vive solo mientras la aplicación permanece en ejecución. No hay
almacenamiento en dispositivo ni API FastAPI para tareas terminadas. Al cerrar
la aplicación o reiniciarse el proceso se perderán estos estados. Además,
«Objetivos» reales e Inicio no tienen todavía una fuente común persistente;
cuando se integren deben utilizar el mismo contrato, con autorización por
usuario, o un contrato equivalente respaldado por el backend.
