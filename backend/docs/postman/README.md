# Pruebas de la API con Postman

P-17 agrega exportación propia antes del borrado y recuperación del recibo con
una clave aleatoria independiente. No se ejecutó Newman para esta ampliación;
el registro histórico no cubre estas solicitudes.

Importa [Eunora_Backend_API.postman_collection.json](Eunora_Backend_API.postman_collection.json)
y ejecuta toda la colección en orden, con una iteración. `base_url` apunta a
`http://localhost:8000`. Docker Compose debe estar iniciado.

Cada ejecución crea un perfil nuevo. Guarda los IDs de las respuestas y autoriza
el procesamiento de métricas del perfil sintético. P-12 añade siete solicitudes
para consentimiento propio, creación/replay, historia, detalle, exportación y borrado
de bienestar. Ajustar `wellbeing_notice_version` si cambia el aviso desplegado.
La cobertura vigente de rutas se consulta en el [inventario OpenAPI](../api-inventory.md);
la colección también conserva solicitudes de preparación y comprobaciones negativas.
P-14 añade una consulta `support/context` sin escrituras para comprobar el origen
personal de mensajes y el origen explícito por reglas de una sugerencia/ausencia.
P-03 añade el PATCH de preferencias y P-04 las lecturas/eventos de foco y la clave
de fin. La ejecución histórica de 70 solicitudes documentada abajo es anterior
a estas ampliaciones y no las valida. La colección actualizada no se ejecutó aquí.

La rotación se ejecuta antes de eliminar el perfil de prueba y actualiza el Bearer.
Después de eliminar ese perfil, se crea una sesión independiente para comprobar
la revocación. Ese último perfil queda vacío y sin sesión activa: revocar el token
no elimina el perfil. Ejecuta esta colección contra un entorno de desarrollo.

Las fechas de los fixtures usan UTC. Los hábitos usan la fecha actual y la agenda
usa mañana, para que el horario de ejecución no impida replanificar. Las métricas
usan los últimos diez minutos dentro de una intención con intervalo explícito.

Las pruebas de intervención requieren el detector `rules` con sus umbrales
predeterminados. Si el servidor usa otras versiones de avisos, ajusta
`privacy_notice_version` y `consent_notice_version`. Las pruebas exigen una
intervención real y una propuesta aplicable; no omiten solicitudes para ocultar
un fallo de preparación.

## Ejecución con Newman en Docker

Desde la raíz `E:\Proyecto`, con la red `proyecto_default` creada por Compose:

```powershell
docker run --rm --network proyecto_default `
  --mount "type=bind,source=${PWD},target=/workspace,readonly" `
  --workdir /workspace postman/newman:alpine `
  run docs/postman/Eunora_Backend_API.postman_collection.json `
  --env-var base_url=http://api:8000
```

## Diagnóstico del reporte original

Se reprodujeron sus 117 comprobaciones exitosas y 13 fallidas. Para Newman se
sustituyó solamente el cálculo de fecha con `Intl`, no disponible en su sandbox,
por la misma fecha de Santiago suministrada desde el host. Las respuestas fueron:

| Solicitudes fallidas | Causa confirmada | Corrección |
| --- | --- | --- |
| Preview de agenda (409) | La actividad de hoy a las 09:00 ya había comenzado. | Actividad y consulta para mañana, en UTC. |
| Detalle de intención (404) y finalización de foco (404) | Variables con UUID de ejemplo, pese a crear recursos reales. | Guardar los IDs devueltos. |
| PATCH de intención (422) | `active` no es un estado válido de intención. | Usar `planned`. |
| Activar intención personal (422) y consultar actual (404) | `preset` sin el `statement_key` obligatorio; la creación falla. | Usar `custom_local`, sin texto personalizado en el backend. |
| Crear métrica (422) | El fin a las 10:00Z era anterior al inicio. También faltaban consentimiento y contexto para generar la intervención. | Consentimiento previo, ventana reciente válida y contexto de intención; capturar el ID real de intervención. |
| Responder, listar respuestas y guardar feedback (tres 404) | UUID de ejemplo sin intervención existente. | Usar la intervención creada por la métrica. |
| Registrar consentimiento (422) | `privacy_notice` con `granted`. | `acknowledged` y versión del aviso de privacidad. |
| Rotar y revocar sesión (dos 401) | Se eliminó el perfil antes de usar la sesión. | Rotar antes de eliminar; usar una sesión independiente para revocar. |

No fue necesario modificar el backend. Su validación y los controles de acceso
respondieron según el contrato.

La ejecución corregida terminó con **157 comprobaciones exitosas, cero fallos y
70 solicitudes HTTP**. Incluyó Preview y Apply, los flujos de intervención y una
respuesta 401 al reutilizar el token revocado. El
[informe de validación](validation.json) contiene resultados sin credenciales,
cuerpos de respuesta ni IDs de perfiles.
