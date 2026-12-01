# Correcciones actuales de Enfoque 02.2 y 02.3

## Preparación 02.2

- **Clásico (25+5), Equilibrado (30+10) y Profundo (45+15)** conservan valores fijos.
- «Personalizar» crea o actualiza una **cuarta opción Personalizado**, sin mutar los tres presets.
- Se validan 1–180 minutos de enfoque y 0–60 minutos de descanso.
- Al cambiar la actividad se mantiene la duración elegida durante la vida de 02.2; no existe almacenamiento persistente de la preferencia.
- «Eunora te sugiere» es independiente y proviene del repositorio.
- Las tareas se consultan mediante `FocusTaskCompletionStore` compartido. Al regresar de un temporizador se reconstruye el listado si la preparación sigue montada.

## Temporizador 02.3

- `FocusTimerController` administra pausa, reanudación y tiempo local medido mediante Stopwatch.
- El contador de bloques completos solo incrementa cuando se agota un bloque de enfoque.
- Si el descanso > 0, 02.4 espera una decisión explícita tras concluirlo.
- `FocusCurrentTaskRow` mantiene un único control accesible para expandir tareas; el texto largo no se superpone con «Ver más».
- `FocusActivityTaskSection` usa un layout flexible para objetivo y tarea actual.

## Adaptación de pantalla

Se elimina el estiramiento vertical del lienzo 360×800 mediante `FocusCanvasViewport`; en tamaños pequeños aparece scroll. La barra de navegación inferior utiliza objetivos táctiles nativos en un `Row` flexible. Queda pendiente una refactorización progresiva del resto de pantallas para un soporte completo de contenido dinámico y tamaños de texto de accesibilidad.

## Límites

La lógica sigue siendo local, con repositorios demo/empty cuando corresponda. No se registran sesiones, tareas ni duraciones en FastAPI/PostgreSQL. El modo No molestar no está implementado.
