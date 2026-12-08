# BE-5 · Títulos de objetivos y hábitos (DAT01)

[BE-15](be15-synced-content.md) amplía este contrato y conserva las
operaciones de título descritas aquí. Consulta allí la integración vigente.

Los registros estructurados ya pertenecían al perfil del servidor. Flutter guardaba
los títulos personalizados en las preferencias del dispositivo, por perfil e ID de
cliente. El inicio de sesión recuperaba los registros de PostgreSQL y el segundo
dispositivo carecía del texto necesario para mostrarlos.

BE-5 permite guardar `Goal.title` y `Habit.title` mediante la API existente.
PostgreSQL es la fuente de verdad para títulos sincronizados. El token Bearer
determina el perfil y el servidor comprueba `Account.profile_id` dentro del bloqueo
del propietario. El registro por correo y la vinculación de Google conservan el
perfil y los IDs existentes. Iniciar sesión en otra cuenta abre su propio perfil.
Las sesiones revocadas conservan la respuesta `401` del mecanismo existente.

## Contrato HTTP

| Operación | Comportamiento |
| --- | --- |
| `POST /api/v1/goals`, `POST /api/v1/habits` | `title` opcional. Omitido o `null` crea el registro sin título y conserva el fingerprint histórico. Un texto participa en el fingerprint de una nueva creación. `201` para crear y `200` para repetir el POST original con el estado actual. El mismo ID de cliente con otro contenido da `409`. |
| `GET /api/v1/goals[/{goal_id}]`, `GET /api/v1/habits[/{habit_id}]` | `title` es un string o `null`. También aparece en cada hábito de `GET /api/v1/habits/daily-summary?date=YYYY-MM-DD` y en las proyecciones de hábitos de `GET /api/v1/agenda/{day,range,unscheduled}`. |
| `PATCH /api/v1/goals/{goal_id}`, `PATCH /api/v1/habits/{habit_id}` | Un `title` de texto es una edición explícita. Requiere `If-Match` con el `updated_at` observado al preparar la edición. Omitir `title` o enviar `title: null` conserva el valor almacenado. |
| Las mismas rutas PATCH, con `title_if_missing` | Reciben este campo de texto por sí solo. Si `title` es `null`, lo completan. Si ya existe, devuelven el registro actual con `200` y conservan su título y versión. Se puede omitir `If-Match` en esta operación. |

Los títulos tienen entre 1 y 200 puntos de código Unicode. Se conservan los
espacios legítimos, las tildes, la ñ y los emojis. Una cadena compuesta por
espacios, un valor de otro tipo, un NUL o un sustituto Unicode aislado produce
`422`. El texto es independiente de `label_kind` y `label_key`. El envío de
texto desde un perfil sin cuenta devuelve `403 account_required`. Un recurso ajeno
o inexistente devuelve `404`. Un recurso archivado devuelve `409` en PATCH y
conserva su título en el detalle y la exportación.

Dos ediciones que parten de la misma versión se serializan con el bloqueo
existente. Después de la primera modificación, la segunda recibe `409`. Una
edición sin `If-Match` también recibe `409`, y un valor de cabecera inválido
recibe `422`. La versión cubre toda la fila. Una modificación concurrente de
horario, finalización u otro campo puede exigir recargar antes de editar un título.
La carga inicial se comprueba bajo el mismo bloqueo y la primera escritura gana.

Crear un objetivo mediante `POST /api/v1/goals`.

```json
{
  "client_goal_id": "cdba4822-c07f-4d44-a81a-1575be5372a5",
  "label_kind": "custom_local",
  "title": "Preparar la presentación"
}
```

Crear un hábito mediante `POST /api/v1/habits`.

```json
{
  "client_habit_id": "17d21443-9a30-45ec-8c19-d38f87470f4b",
  "label_kind": "custom_local",
  "title": "Leer después de almorzar",
  "frequency_type": "daily",
  "time_zone": "America/Santiago"
}
```

Editar el objetivo con `PATCH /api/v1/goals/e6b4d2ae-840a-482b-b108-5d821672bd45`
y `If-Match: "2026-12-07T15:00:00Z"`. La edición del hábito usa el mismo
cuerpo y el `updated_at` del hábito.

```json
{"title": "Practicar la presentación"}
```

El detalle posterior del objetivo, incluso desde otra sesión de la cuenta.

```json
{
  "id": "e6b4d2ae-840a-482b-b108-5d821672bd45",
  "client_goal_id": "cdba4822-c07f-4d44-a81a-1575be5372a5",
  "label_kind": "custom_local",
  "label_key": null,
  "title": "Practicar la presentación",
  "completed_at": null,
  "archived_at": null,
  "created_at": "2026-12-07T15:00:00Z",
  "updated_at": "2026-12-07T15:05:00Z",
  "total_tasks": 0,
  "completed_tasks": 0,
  "progress_percentage": 0
}
```

El detalle del hábito creado, desde `GET /api/v1/habits/46123022-540f-4934-a62d-d8cf1fb1bd06`.

```json
{
  "id": "46123022-540f-4934-a62d-d8cf1fb1bd06",
  "client_habit_id": "17d21443-9a30-45ec-8c19-d38f87470f4b",
  "goal_id": null,
  "label_kind": "custom_local",
  "label_key": null,
  "title": "Leer después de almorzar",
  "frequency_type": "daily",
  "days_of_week": null,
  "times_per_week": null,
  "scheduled_time": null,
  "time_zone": "America/Santiago",
  "is_active": true,
  "archived_at": null,
  "created_at": "2026-12-07T15:00:00Z",
  "updated_at": "2026-12-07T15:00:00Z"
}
```

## Carga inicial de títulos históricos

1. Con la opción de sincronización autorizada, listar los registros propios del
   perfil activo. Usar `client_goal_id` o `client_habit_id` para localizar el
   título local original de ese mismo perfil con `LocalContent.read` y el `id`
   del servidor para construir la ruta. Excluir etiquetas obtenidas del catálogo
   y textos de interfaz para registros sin título.
2. Para cada registro editable con `title: null` y texto local disponible,
   enviar `PATCH /api/v1/{goals|habits}/{id}` con el cuerpo siguiente. Procesar el
   `title` y el `updated_at` de la respuesta como los valores vigentes.

   ```json
   {"title_if_missing": "Título del dispositivo original"}
   ```

3. Repetir esta operación si se pierde la respuesta. Si otro dispositivo ya
   guardó un título, el resultado conserva ese valor. Si el texto original se
   perdió en todos los dispositivos, PostgreSQL solo puede devolver `null`.

## Integración para Tania y Facundo

- En `api_repositories.dart`, leer `row['title']` en `ApiGoalsRepository._goal`
  y en la carga de hábitos. Enviar `title` al crear registros nuevos cuando
  corresponda y al editar explícitamente el nombre. Omitirlo en cambios de
  progreso, frecuencia, horario y otras ediciones. Mantener el POST original
  de una creación pendiente, incluidos su UUID y los campos congelados. Usar
  `title_if_missing` para registros que ya existen en el servidor.
- En `local_content.dart`, hacer que `readLabel` priorice el título remoto de
  objetivos y hábitos cuando esté disponible. Conservar el título histórico
  del mismo perfil mientras el servidor devuelva `null` y mantener la resolución
  del catálogo. Si hay una edición pendiente, conservarla como pendiente hasta
  recibir la confirmación. Mantener las claves por URL, perfil y UUID de cliente.
  Aplicar el mismo criterio a las proyecciones de hábitos de
  `api_agenda_store.dart`.
- En `anonymous_sessions.dart`, iniciar la carga solo después de confirmar
  la cuenta, el ID de perfil y la autorización de sincronización. Tras
  vincular correo o Google al mismo perfil, reutilizar sus claves. Tras un cambio
  de perfil, usar únicamente el almacenamiento y la cola de la cuenta activa.
- En `durable_operations.dart`, usar la versión observada cuando el usuario
  preparó una edición, conservarla con la solicitud y mantener la validación
  de propietario en cada envío. Ante `409`, recargar y reconciliar con el
  usuario si su intención sigue pendiente. La carga inicial admite reintentos
  sin `If-Match`; si se integra con la cola existente, permitir esa excepción
  únicamente para el PATCH que contiene solo `title_if_missing`. Para una
  edición fuera de la cola, exponer `ifMatch` en `ApiClient.request` y pasarlo
  al transporte existente. Ante `401`, recuperar la sesión del mismo perfil
  antes de continuar.
- En los editores de objetivos y hábitos, validar 200 puntos de código con el
  criterio de `String.runes.length` de Dart. Para títulos locales anteriores
  al límite, ofrecer edición antes de sincronizar y conservar el original
  hasta que se confirme el cambio.

Las tareas de objetivos conservan sus IDs, orden y progreso; sus títulos se
leen de las preferencias locales. Recuperar la lista de pasos con sus nombres
en un dispositivo nuevo requiere una decisión y trabajo propios. La categoría,
duración, fecha límite y otros metadatos de objetivo que el cliente guarda
solo localmente también requieren revisión si QA exige recuperarlos. El estado
de DAT01 de extremo a extremo depende de la integración y de una prueba desde
dos dispositivos.

## Privacidad y habilitación

La política visible y el aviso de Google de `auth_account_widgets.dart`, la
pantalla de perfil anónimo, la elección de cuenta en onboarding y el resumen
de privacidad en `profile_account_widgets.dart` describen los títulos privados
como locales. Antes de habilitar los envíos, actualizar los avisos para explicar
qué títulos se almacenan, con qué finalidad, cómo se recuperan y cómo se
gestionan las copias y la eliminación. Coordinar y registrar una elección
informada para sincronizar, incluida la carga de títulos existentes. El
registro, Google y el acuse actual de privacidad acreditan pasos distintos
de la autorización de sincronización. La API de BE-5 comprueba la titularidad
de la cuenta. La integración debe aplicar esa elección antes de enviar texto.

La exportación personal incluye los títulos propios, incluso de registros
archivados. La eliminación definitiva del perfil los elimina con sus filas
mediante las cascadas existentes. Los títulos quedan fuera de las fuentes de
datos de ML y del estado firmado de replanificación. Los errores de validación
y los logs de solicitudes omiten el contenido de los títulos. Los procesos
de observabilidad del cliente y del servidor deben conservar esa exclusión.

## Migración

Aplicar Alembic `20261207_0030` desde `20261207_0029` antes de arrancar la
versión nueva del backend. Agrega dos columnas nullable `VARCHAR(200)`.
Los registros existentes quedan con `title: null` y mantienen sus claves,
fingerprints, relaciones e historial. El downgrade elimina las columnas y
descarta definitivamente los títulos sincronizados. Tras un downgrade, un
cliente antiguo tampoco puede reproducir un POST cuyo fingerprint original
incluía un título. Los fingerprints y las filas se conservan.
