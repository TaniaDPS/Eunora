# P-03 — Onboarding, consentimiento y preferencias persistentes

Fecha: **7 de noviembre de 2026**. Estado: **confirmada por el solicitante**, tras
fusionar [backend #37](https://github.com/sebastiancortes98/bienestar-digital-backend/pull/37)
en `45ef39c` y [frontend #10](https://github.com/FacundoLazo71/eunora-frontend/pull/10)
en `d5e5c23`.

Bases: backend `18c31c4` y frontend `9bbe34b`, después de la confirmación de
P-02 y la fusión de backend #36/frontend #9. La confirmación recibida habilita
P-04, limitada al backend. Los PRs posteriores no se fusionan automáticamente.

## Contrato y comportamiento

- El modo API conserva frecuencia e intención elegidas durante la entrada y
  confirma las áreas de mejora antes de guardar. Envía áreas con el PUT existente
  y aplica frequent=6, balanced=4, calm=1 como máximo móvil de 24 horas.
- Las decisiones sin texto privado se guardan antes de crear la sesión. Si el
  proceso termina después del alta, la restauración abre los ajustes pendientes,
  conservando la misma credencial; no omite el onboarding por existir una sesión.
  Antes de reintentar escrituras se conserva el borrador actualizado.
- Procesamiento de métricas y entrenamiento tienen controles independientes,
  inicialmente según `GET /privacy/consents`. El aviso de privacidad y los permisos
  Android no conceden ninguno. Continuar sin consentimientos mantiene la app usable.
- Cada cambio usa la versión del aviso mostrada. Una versión nueva exige volver
  a cargar y elegir; no se concede automáticamente el aviso nuevo. Tras una respuesta
  perdida, se consulta el estado antes de repetir un evento ya confirmado.
- No existe recolector ni entrenamiento nuevo en esta tarea. El backend mantiene
  el rechazo de métricas sin consentimiento vigente y la extracción de entrenamiento
  exige también procesamiento vigente. El permiso UsageStats sigue en P-08.
- `PATCH /profiles/me/intervention-preferences` cambia solo campos presentes y
  valida el resultado combinado. Pausa y horas admiten null; las dos horas deben
  formar un par en el estado resultante. Zona IANA, booleanos estrictos y estilo
  controlado impiden ajustes ambiguos. Todas las escrituras comparten el lock del
  perfil con activaciones, métricas y consentimientos.
- El PUT conserva la sustitución de los cinco campos originales. Un cliente viejo
  que omite campos nuevos conserva sus valores nuevos; no puede habilitar sugerencias
  desactivadas simplemente por enviar el antiguo contrato.

| Campo nuevo | Comportamiento |
| --- | --- |
| `suggestions_enabled` | Veta nuevas sugerencias si es false; conserva registros e historial. |
| `intention_deviation_enabled` | Veta el disparador de desviación si es false. |
| `support_style` | `brief`, `reflective`, `practical` seleccionan plantilla; `disabled` veta apoyo automático. No modifica score, explicación, estrategia ni variables ML. |
| `notifications_enabled` | Guarda elección de avisos futuros. No concede permiso ni implementa entrega Android; se declara pendiente en UI hasta P-15. |

Los disparadores de tiempo continuo y patrones todavía no existen: en modo API
se muestran como no disponibles, sin interruptores simulados. El registro emocional
se configura en P-12, con su elección de almacenamiento propia. No se activa su
interruptor demo desde el onboarding API. El calendario externo permanece fuera
de anon-v1.

Las preferencias de sugerencias, pausa y estilo tienen efecto antes de generar.
`GET /interventions?deliverable_only=true` vuelve a comprobar consentimiento,
disparador, pausa, horario y habilitación al consultar candidatas pendientes o
pospuestas vencidas; devuelve cabeceras paginadas aun cuando no puede entregar.
No vuelve a aplicar el cupo de generación al entregar una sugerencia ya contabilizada.
El GET sin filtro conserva historia y no debe usarse como transporte de avisos.
El transporte/UI completo de intervenciones sigue en P-10 y los avisos en P-15.

La activación de intención aplica la frecuencia elegida; un ajuste manual posterior
del máximo persiste hasta la siguiente activación. Replays no restablecen ese
máximo ni los otros controles. Flutter deja de enviar `balanced` fijo: conserva la
frecuencia de la intención actual o, para la primera, la elegida en onboarding.
Frases, apodos y notas privadas no se añaden a ningún payload.

## Migración y compatibilidad

Head: **`20261107_0015`**, desde `20261102_0014`. Añade columnas a la tabla de
preferencias existente: sugerencias/desviación true, estilo brief, avisos false.
Preserva pausa, horario, zona, límite y `updated_at`. El downgrade elimina solo las
cuatro columnas y su check; se comprueba upgrade/downgrade/reupgrade con datos.
No añade tablas ni rellena consentimientos. Actualiza configuración por defecto,
`.env.example`, readiness/CI y las expectativas de head vigentes de las pruebas.
Un entorno con `.env` anterior debe actualizar `EXPECTED_DB_REVISION` al migrar.

OpenAPI suma **68 operaciones**, **65 protegidas**. El inventario se regenera y
la colección Postman incorpora el PATCH sin borrar la evidencia histórica.

## Validación y límites

| Comprobación local | Resultado |
| --- | --- |
| Suite backend sin integración | **1.713 aprobadas, 273 deseleccionadas**, 191,71 s. |
| Ruff y formato backend | Aprobados, 169 archivos. |
| Mypy | Aprobado, 87 archivos. |
| OpenAPI y cadena Alembic | Inventario actualizado; head único `20261107_0015`. No migra una base. |
| Suite Flutter | **281 aprobadas, una live omitida**, 2 min 15 s. |
| Formato Flutter y análisis | 244 archivos; sin problemas. |

Las pruebas cubren actualización parcial/PUT antiguo, aislamiento, validación sin
escritura, veto de generación y conservación de métricas, plantillas e historial.
PostgreSQL añade persistencia entre sesiones, actualizaciones concurrentes, replay
de activación y migración con datos. Flutter comprueba recuperación del borrador,
respuesta perdida de consentimiento, versiones, frecuencia, controles reales y
reapertura de preferencias. Los resultados finales se registran en los PRs.

No se ejecutó un APK en teléfono físico ni se certifican C01/C08/C14 completos.
Uso Android, entrega de avisos, borrado/exportación y validación integral mantienen
sus tareas P-08/P-09/P-15/P-17/P-19/P-20. No se declara un porcentaje nuevo ni ML
apto para uso real por aprobar esta implementación.
