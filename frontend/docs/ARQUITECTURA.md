# Arquitectura móvil y contratos

## Navegación principal

`EunoraShell` controla las secciones Inicio, Enfoque y Analítica. Las pantallas secundarias se abren mediante `Navigator.push`; al seleccionar una sección en la barra inferior, `_selectTab` cierra primero las rutas secundarias hasta volver a la ruta raíz y después cambia la pestaña. Esto también permite volver al resumen de la sección seleccionada al tocar nuevamente su ícono.

- **Inicio:** `EunoraHomePage` usa `HomeRepository`. El acceso a hábitos abre `EunoraMisHabitosPage` y comparte `HabitRepository` y `GoalsRepository`.
- **Enfoque:** `EunoraFocusPage` → `EunoraPrepareFocusPage` → temporizador/pausa → resultado. La selección conserva `AgendaActivity.id`.
- **Analítica:** `EunoraAnalyticsPage` es la raíz de la sección; desde ella se abren Tiempos, Bienestar, Progreso y Patrones.

## Datos

- `HomeRepository`: Inicio, actividades de la agenda e intención activa.
- `FocusRepository`: actividades elegibles y progreso de objetivos.
- `FocusPreparationRepository`: contenido de preparación por actividad o enfoque libre y mensaje personal.
- `GoalsRepository`: objetivos y tareas compartidas con Enfoque.
- `HabitRepository`: hábitos y sus registros de cumplimiento.
- `MessagesInterventionsRepository`: mensajes, estado activo/inactivo e historial de intervenciones.
- `AppDependencies`: crea e inyecta repositorios, stores compartidos y fuentes de datos. Las páginas y widgets reciben estas dependencias y no construyen implementaciones demo, empty o remotas.
- `EunoraShell`: coordina navegación y entrega las dependencias creadas por `AppDependencies`; no selecciona implementaciones de datos.
- `Demo*Repository`: datos ilustrativos en memoria.
- `Empty*Repository`: respuestas vacías para comprobar estados sin datos.

**No es una base de datos.** Los datos finales serán provistos por FastAPI/PostgreSQL; aquí no se deben guardar credenciales ni tokens opacos sin almacenamiento seguro.

## Recursos

- `assets/images/shared`: iconos de navegación por estado.
- `assets/images/inicio`: recursos exclusivos de Inicio.
- `assets/images/enfoque`: recursos exclusivos de Enfoque.
- `assets/images/analitica`: recursos exclusivos de Analítica, bienestar, hábitos y progreso.

No se duplican iconos compartidos ni se usan frames completos como imágenes de UI.

## 03.10–03.15 · Hábitos, mensajes e intervenciones

`EunoraShell` entrega las dependencias de `AppDependencies` a la sección de Analítica. `EunoraAnalyticsPage` propaga `GoalsRepository`, `HomeRepository`, `HabitRepository` y la misma instancia de `MessagesInterventionsRepository` hacia las pantallas que las necesitan.

### Pantallas y conexiones

- **03.10 Mis hábitos** (`EunoraMisHabitosPage`): muestra los hábitos y permite abrir 03.11. Recibe `HabitRepository` y `GoalsRepository`.
- **03.11 Agregar hábito** (`EunoraAgregarHabitoPage`): guarda en el mismo `HabitRepository`; al volver, 03.10 recarga la lista.
- **03.12 Mis mensajes** (`EunoraAnalyticsMessagesPage`): lista mensajes, contador de activos, activar/desactivar y editar. Se abre desde **03.6 → Mis mensajes → Ver todos**.
- **03.13 Crear mensaje** (`EunoraAnalyticsMessageEditorPage`): texto, intención actual, objetivo opcional y momentos de aparición. Se abre desde 03.12; al guardar vuelve a 03.12 y actualiza la lista.
- **03.14 Intervenciones** (`EunoraAnalyticsInterventionsPage`): filtros por estado y acceso al detalle. Se abre desde **03.6 → Intervenciones → Ver todas** o tocando su tarjeta.
- **03.15 Detalle de intervención** (`EunoraAnalyticsInterventionDetailPage`): motivo, respuesta, resultado e información utilizada. Se abre al tocar un registro de 03.14.

### Navegación inferior

La barra inferior de las pantallas secundarias delega el cambio de sección a `EunoraShell`. El controlador central cierra la pila secundaria antes de cambiar de pestaña, evitando que una pantalla de Analítica permanezca visible encima de Inicio o Enfoque. Si se vuelve a seleccionar Analítica desde una pantalla hija, se regresa a 03.1.

### Límites de datos

- Los mensajes e intervenciones de demo no son registros reales del usuario.
- El guardado actual es en memoria; no se conecta a endpoints FastAPI.
- La acción **Repetir actividad** actualiza el registro a aceptado nuevamente; no inicia una pausa guiada porque el flujo 06 aún no está integrado.
