# BE-8 P1: alcance del consentimiento de captura general

Corrección sobre el PR #9 y el SHA auditado
`b43a562644a9ec9bfef6904191a34f71388c7f1b`. No se modifican Flutter/Kotlin.

## Hallazgo confirmado

`profile_consent_row.dart` presenta «Categorías y tiempos durante el enfoque»;
onboarding reutiliza esa fila y describe observar apps durante Enfoque.
`privacy_page.dart` pasa `required_notice_version` al registrar consentimiento.
`ApiSettings.setConsent` solo envía una versión presentada, incorporada al cliente,
para `wellbeing_history`. Por tanto, comprobar que `consent-v1` estaba vigente
en toda la ventana no acreditaba autorización para procesar uso fuera de Enfoque.

## Configuración segura

| Variable | Valor predeterminado | Alcance |
| --- | --- | --- |
| `USAGE_METRICS_NOTICE_VERSION` | `consent-v1` | Autorización histórica de Enfoque |
| `USAGE_METRICS_GENERAL_NOTICE_VERSION` | `usage-general-v1` | Aviso ampliado: incluye Enfoque y uso cotidiano |
| `GENERAL_USAGE_CAPTURE_ENABLED` | `false` | Habilitación operativa del servidor para general/desconocido versionado |

Las versiones deben ser distintas, no vacías y de hasta 30 caracteres. Una
configuración que las iguale falla al iniciar. **No cambiar la versión histórica
para activar captura general**: eso invalidaría consentimientos previamente válidos.
No hay tablas, tipos de consentimiento ni migraciones nuevos. Se reutiliza el
historial `usage_metrics_processing`, con una única última decisión por propietario.

Con la configuración existente, `general_usage_v1` y `unknown_v1` reciben **403
`general_usage_capture_disabled`**, incluso si ya existe una concesión ampliada
o se reintenta un registro existente. El flag no concede consentimiento, no
activa captura nativa y no se cambia en Railway desde este PR.

El orden de comprobaciones sigue exigiendo primero consentimiento de procesamiento
actual. Si no hay ninguno activo puede devolverse `usage_metrics_consent_required`
antes del error del flag.

La habilitación requiere coordinar primero el aviso de Perfil/onboarding y los
productores Kotlin/Flutter. Puede registrarse el aviso ampliado con el flag apagado
para preparar esa coordinación; ello **no permite recibir captura general**.

## Concesión explícita y revocación

El frontend actualizado debe presentar el texto ampliado, obtener una decisión
expresa y enviar, por ejemplo:

```json
{
  "client_event_id": "85021747-91cd-47a2-9ca4-eaa5ef7ace5a",
  "consent_type": "usage_metrics_processing",
  "action": "granted",
  "notice_version": "usage-general-v1",
  "presented_notice_version": "usage-general-v1"
}
```

`presented_notice_version` identifica el aviso incorporado al cliente y realmente
presentado. **Nunca se copia de `required_notice_version`**. Se reutiliza la
protección ya utilizada para bienestar: ausencia o versión distinta en una
concesión ampliada devuelve **409 `consent_version_mismatch`**, incluso en
replays idempotentes y antes de persistir. El campo no crea almacenamiento nuevo;
la versión de alcance queda en `ConsentEvent.notice_version`.

Esto impide que el cliente antiguo descrito arriba amplíe el alcance copiando
la versión del servidor. Es una barrera de compatibilidad, no una prueba
criptográfica de que se mostró una pantalla. Un cliente modificado puede
declarar el campo; el aviso y la interacción real deben verificarse al integrar
frontend. No se afirma funcionamiento integrado con este cambio de backend.

La revocación desde cualquier cliente sigue disponible sin `presented_notice_version`,
incluidas versiones anteriores del aviso:

```json
{
  "consent_type": "usage_metrics_processing",
  "action": "revoked",
  "notice_version": "consent-v1"
}
```

Revocar desactiva **todo el tipo**, ambos alcances. Repetir después una concesión
antigua con el mismo ID no reactiva el permiso. Una nueva concesión histórica
solo devuelve autorización histórica; una ampliada nueva no autoriza ventanas
anteriores a ella ni al intervalo revocado.

## Recepción, lectura y Enfoque

Para general y `unknown_v1`, además del flag:

1. El último evento al recibir debe ser `granted` del aviso ampliado actual;
   una concesión histórica produce **403 `general_usage_consent_required`**.
2. El aviso ampliado debe estar vigente ya al inicio de la ventana.
3. No puede haber revocación, concesión de alcance reducido ni aviso incompatible
   desde ese inicio hasta la recepción. Se conserva el control temporal BE-8.

`unknown_v1` no tiene referencia a foco y no puede acreditar que procede de él;
se exige el mismo alcance ampliado. Así no permite eludir las restricciones
cambiando el marcador de una captura cotidiana.

Los cuerpos históricos conservan sus contratos y significado. Sus registros sin
contexto no se convierten en captura general verificada. No se puede certificar
la procedencia nativa de un cuerpo histórico solo a partir de sus agregados.
Tampoco se revalida ni borra retroactivamente información recibida antes de esta
corrección; una concesión nueva no la transforma en evidencia autorizada.

`focus_work_v1` y el flujo histórico de Enfoque aceptan cualquiera de los dos
avisos: el ampliado incluye expresamente Enfoque. El flag apagado no bloquea
Enfoque con autorización válida. Una transición de aviso histórico a ampliado
no interrumpe una ventana de foco autorizada. No se cambian categorías, umbrales,
acumulación, consumo ni supresión BE-2. En `session_offtask.py` solo se reutiliza
la lista central de avisos que autorizan foco para hallar la primera concesión
válida tras una revocación; así la ampliación no pierde el límite temporal existente.

`GET /privacy/consents` conserva sus campos:

- Con último aviso histórico: activo/vigente para ese alcance y
  `required_notice_version=consent-v1`, aun si se habilita el flag.
- Con último aviso ampliado: activo/vigente para ese alcance y
  `required_notice_version=usage-general-v1`.
- `is_active` por sí solo **no acredita alcance general**. El cliente actualizado
  debe comprobar acción, versión exacta del aviso ampliado incorporado y estado vigente.
- Una revocación de cualquier versión siempre deja `is_active=false`.

No se promueve silenciosamente a usuarios antiguos desde un GET. Un cliente
antiguo que ya ve una versión ampliada por una aceptación previa tampoco puede
concederla nuevamente sin el campo de presentación.

## Contrato para Tania: Perfil y onboarding

Incorporar un aviso versionado de uso dentro y fuera de Enfoque: propósito,
categorías/tiempos/aperturas agregados, cobertura, funcionamiento condicionado
en segundo plano, controles de pausa/revocación, ausencia de contenido de apps
y separación del entrenamiento. Revisar y aprobar el texto antes de activar
la recepción operativa; BE-8 no suministra una pantalla implementada.

Mostrar por separado autorización histórica y ampliada, sin marcar la segunda
por un consentimiento previo, permiso Android, intención principal o entrenamiento.
Aceptar el aviso debe ser una acción explícita tanto en Perfil como onboarding.
Enviar su versión incorporada en ambos campos del ejemplo. Mantener cuerpo/ID
en la cola durable; una decisión pendiente no habilita captura. Confirmar el
evento y su `occurred_at` en servidor. Conservar revocación accesible desde clientes
antiguos y detener captura local antes de esperar su respuesta HTTP.

## Contrato para Facundo: Kotlin/Flutter

Requerir alcance ampliado confirmado, flag operativo disponible, permiso Android
real, lease vigente, perfil correcto y ausencia de pausa. Una lectura activa del
consentimiento histórico o de `required_notice_version` no basta. El flag es una
condición de recepción del servidor; su valor no prueba disponibilidad nativa.

No enviar general ni `unknown_v1` con autorización histórica; no cambiar marcador
ni omitirlo como fallback ante 403. Al ampliar/reautorizar, comenzar una ventana
nueva a partir de la concesión confirmada, sin consultar o subir períodos previos.
Ante deshabilitación, revocación o cambio de perfil, detener el flujo y descartar
pendientes incompatibles. Mantener los cortes, idempotencia, cobertura y reglas
de transición documentados en el contrato principal BE-8.

## Independencia y pendientes

Ni el flag ni el consentimiento conceden permisos Android ni prolongan leases.
`model_training` sigue siendo independiente. La extracción BE-6 que solicita
una versión exacta mantiene su política: no se promueven muestras nuevas bajo
otro aviso automáticamente. No se entrenan ni activan modelos operativos.

Capacidad backend, autorización ampliada y captura general integrada son tres
estados distintos. Este cambio habilita el segundo solo tras decisión expresa y
condiciona la recepción del primero; el tercero requiere frontend, Kotlin y
validación conjunta posteriores. No implementa BE-9, BE-10 ni BE-7.
