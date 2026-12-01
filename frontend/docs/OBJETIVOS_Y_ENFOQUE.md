# Objetivos y sesiones de enfoque — decisión de arquitectura

**Sí, se implementará el alta/edición/eliminación de objetivos.** Los objetivos creados por el usuario deberán aparecer en el selector de 02.1 y poder usarse en 02.2.

## Reglas funcionales que evitaremos duplicar

- **Objetivo**: meta creada por el usuario (ID estable, título, estado, opcionalmente tareas y fecha).
- **Actividad de agenda**: acción con horario y categoría; no equivale automáticamente a un objetivo.
- **Sesión de enfoque**: intervalo de tiempo asociado a objetivo o actividad, o en modo libre.
- El progreso de **objetivos** se calcula sobre objetivos reales; no se cuenta como "objetivos completos" toda actividad de agenda marcada.
- Un objetivo creado aparece en su listado y en los selectores de Enfoque desde **la misma fuente**, sin copiarlo a repositorios demo independientes.
- En ausencia de objetivos o actividades, ofrecer **enfoque libre** y estados vacíos explícitos.
- Una vez disponible el backend, el frontend trabajará con `GoalsRepository`/`FocusSessionRepository` (contratos a definir verificando las APIs existentes), sin insertar lógica de PostgreSQL en los widgets.

## Estado de implementación

- **02.1**: actualmente toma actividades de agenda elegibles a través de `FocusRepository`. La acción "Crear un nuevo objetivo" todavía está pendiente de implementar y **no debe registrarse como realizada**.
- **02.2**: permite preparar una sesión para la actividad elegida o libre, con tareas demo cuando corresponde.
- **02.3**: el temporizador local acepta la misma selección mediante `FocusSessionPlan` (ID de actividad), duración y mensaje. No registra sesiones reales.
- **Siguiente trabajo de objetivos**: modelos + repositorio compartido, pantalla Crear/Editar objetivo en Figma, selector combinado con identificadores de tipo y pruebas del recorrido crear → elegir → preparar → iniciar.

## Integración futura

Antes de implementar adaptadores HTTP confirmar contratos efectivos del backend FastAPI, autorización por propietario, endpoints de objetivos, sesiones y manejo de fallos. No convertir objetivos en actividades automáticamente sin una regla funcional acordada.
