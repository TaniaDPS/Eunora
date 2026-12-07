# ANA02 — Uso observado y actualización de Tiempos

## Alcance

Base: commit `19d8d62` de `dev/facundo` (contratos BE-3, BE-8 y BE-9 ya
incorporados). La captura Android de esta versión sigue limitada a bloques de
trabajo de Enfoque confirmados, con permiso real, consentimiento vigente y
servicio autorizado. No se modifica el capturador Kotlin, el contrato REST,
Machine Learning, la migración ni el consentimiento de uso cotidiano.

`GENERAL_USAGE_CAPTURE_ENABLED=false` debe mantenerse hasta integrar BE-8 en
Android/Flutter y presentar expresamente el aviso `usage-general-v1` (incluido
`presented_notice_version`), sin reutilizar automáticamente `consent-v1`.
BE-9 permite reglas recreativas y de descanso, y BE-3 permite entrega segura de
intervenciones; ninguno de estos contratos, por sí solo, inicia la captura
cotidiana ni entrega nuevas notificaciones en el teléfono.

## Corrección

- Entrada y botón Actualizar: comprobar la política de captura y esperar el
  intento de envío elegible antes de GET `analytics/report`. No forzar POST,
  eludir la cola, los límites de frecuencia, el backoff ni los consentimientos.
- Si llegan confirmaciones posteriores, actualizar el mismo período; no hacer
  GET por cada sondeo de Android. Si se confirma una métrica durante un GET,
  programar una nueva lectura al finalizar la anterior.
- Distinguir permiso, consentimiento, pausa, cobertura, ausencia de registros,
  ventanas aún no agrupadas, cola de envío, errores de captura/envío y errores
  de reporte. En un fallo del reporte conservar los datos confirmados solo del
  mismo período y su fecha de generación; al cambiar de período no reutilizarlos.
- Usar fechas del reporte y presentar su `generated_at` en su zona IANA. Los
  detalles de captura local tienen alcance de dispositivo, no del período.
- El gráfico y su leyenda usan segundos reales. `null` se presenta como Sin dato
  y como ausencia de barra; solo un cero observado se presenta como cero.
- El filtro visual opcional de uso recreativo suma `social`, `video` y
  `entertainment` según BE-9. No altera límites, intervención, categorías ni
  consentimiento. No usa la comparación de todo el uso como si fuera recreativa.
  Si falta un desglose reconciliable, no calcula un cero recreativo.
- Las ventanas ambiguas o que atraviesan fronteras del período/día pueden ser
  excluidas por el servidor: no se imputan ni se dividen artificialmente.

## Pruebas automatizadas

Desde `frontend`:

```powershell
$paths = @('lib/core/usage/usage_capture_controller.dart', 'lib/core/usage/usage_metric_uploader.dart', 'lib/features/analytics/widgets/real_analytics_panel.dart', 'test/core/usage_metric_uploader_test.dart', 'test/features/analytics/real_analytics_panel_test.dart')
dart format $paths
flutter analyze
flutter test test/core/usage_capture_test.dart test/core/usage_capture_diagnostics_test.dart test/core/usage_metric_uploader_test.dart test/core/usage_intervention_pipeline_test.dart test/core/analytics_p13_test.dart test/features/analytics/real_analytics_panel_test.dart --reporter expanded --timeout 60s
flutter test --timeout 60s
```

Pruebas añadidas: espera de confirmación de POST, ventana observada corta no
agrupada y envío al detener trabajo, estados independientes, actualización tras
confirmación, espera de actualización manual, retención del último reporte del
mismo período ante error y filtro BE-9. Estas pruebas se deben ejecutar con
Flutter instalado; no se verificaron en el entorno de generación.

## Recorrido controlado en Android con API local (pendiente de ejecutar)

1. Abrir Eunora con un perfil de prueba. En Perfil, conceder permiso de uso
   Android y autorizar las estadísticas de uso según el aviso histórico. No
   autorizar entrenamiento para esta prueba (no es necesario). Verificar que
   la captura no esté pausada y que la zona del perfil sea America/Santiago.
2. Abrir Analítica > Tiempos > Hoy. Anotar hora, registros previos y fecha de
   actualización. Si no hay registros, debe decir Sin dato, no 0 minutos.
3. Iniciar un bloque de Enfoque de 10 minutos con la API disponible. Confirmar
   que el bloque está iniciado. Abrir otra app durante aproximadamente dos
   minutos, con pantalla activa, y volver a Eunora. Finalizar el foco
   normalmente, sin forzar cierre ni cambiar de perfil. Evitar medianoche para
   esta comprobación inicial y anotar horas reales de entrada y salida.
4. En Tiempos, pulsar Actualizar. Los agregados pueden esperar una agrupación
   de 5 minutos o el cierre del trabajo; cada POST mantiene su espaciado y los
   reintentos su backoff. Si hay varios agregados aún en cola, el estado debe
   indicarlo. Cuando se confirmen, la pantalla debe volver a consultar el
   reporte sin cambiar el período seleccionado. La cifra debe corresponder a
   los segundos realmente observados, no necesariamente a toda la duración
   cronometrada (transiciones, exclusiones e inactividad pueden descontarse).
5. Abrir Ver detalle de captura y contrastar última lectura, última ventana,
   registros pendientes y fecha de actualización del reporte. En el gráfico,
   verificar fecha local correcta, categoría y cobertura parcial. Si se
   activa Solo uso recreativo, comprobar que solo se suman las tres categorías
   definidas y que el desglose completo no cambia.
6. Comprobar de manera separada con el perfil de prueba: permiso denegado,
   consentimiento no otorgado, ausencia de registros en otra fecha, error de
   red durante actualización y datos parciales. Los datos confirmados del
   mismo rango pueden permanecer visibles con advertencia; no presentar datos
   de otro rango ni convertir ausencia en cero. Restaurar solo los permisos
   que el usuario decida conceder. Confirmar que fuera de Enfoque no comienza
   captura cotidiana por esta corrección.

Para inspección opcional de la base de datos local de pruebas (desde `backend`):

```powershell
docker compose exec db psql -U eunora_local -d eunora_local -c "SELECT window_start AT TIME ZONE 'America/Santiago' AS inicio_local, window_end AT TIME ZONE 'America/Santiago' AS fin_local, context_type, observed_category, observed_duration_seconds, coverage_complete FROM usage_metrics WHERE window_end >= now() - interval '20 minutes' ORDER BY window_end DESC LIMIT 20;"
```

Usar una base/perfil de prueba aislado para no confundir registros de otros
perfiles. La consulta es de solo lectura y no expone credenciales ni nombres
individuales de apps. Una fila persistida comprueba recepción, no cobertura
completa del día; el GET y la interfaz deben comprobarse por separado.
