# BE-7 — Aceptación de intervenciones en modo sombra

El modelo estima la probabilidad de una aceptación explícita entre intervenciones
elegibles generadas por las reglas. Para el entrenamiento, `ACCEPTED` vale 1
y `REJECTED` e `INTENTIONAL_USE` valen 0. Los historiales ambiguos, aplazamientos
sin resolución y ausencias de respuesta quedan fuera. La evaluación describe la
aceptación en esa población y está sujeta al sesgo de quién responde.

## Captura y persistencia

`rules-session-v1` conserva las ventanas completas que superaron la validación,
el presupuesto de duración y la resolución de solapamientos. Los bloques de
trabajo delimitan la evidencia de foco, excluyendo las pausas y los descansos.
En uso general, `rules-general-v1` toma las filas que cumplen el período,
categorías y alcance de captura de BE-8 y BE-9. Una ventana de un descanso de
foco puede pertenecer a uso general si BE-8 autorizó allí esa captura. Se
mantienen las condiciones y restricciones de entrega de las reglas.

Después de autorizar y crear la intervención, el backend guarda la evidencia
pre-respuesta bajo el bloqueo del propietario. Un savepoint aísla errores de la
escritura opcional. La migración `20261207_0029` agrega `acceptance_shadow`
y una referencia compuesta al propietario de la intervención. Cada intervención
admite una fila de evidencia y una predicción. Los reintentos HTTP recuperan la
intervención original. Las intervenciones anteriores carecen de evidencia v2.

El cálculo de probabilidad se programa después de enviar la respuesta HTTP.
Usa una transacción propia y vuelve a comprobar la autorización antes de guardar.
La predicción queda vinculada por `intervention_id` e incluye el SHA-256 del
modelo y el instante de inferencia. La tarea es de mejor esfuerzo. Si el proceso
termina, el modelo falla o la respuesta del usuario llega primero, la evidencia
puede quedar sin probabilidad.

| Contrato | Versión |
| --- | --- |
| Evidencia | `accumulated-rules-v1` |
| Predictores | `eunora-acceptance-accumulated-features-v1` |
| Dataset | `eunora-acceptance-dataset-v2` |
| Objetivo | `eunora-acceptance-target-v1` |
| Artefacto | `eunora-acceptance-rf-artifact-v2` |
| Taxonomía | `categories-provisional-v1` |

Los predictores son el contexto, el tipo de intención, la categoría declarada,
los segundos observados por categoría, los segundos fuera del objetivo en foco,
la duración del horizonte, la cobertura efectiva, los segundos de trabajo,
el intervalo abarcado por las observaciones y la antigüedad de la última ventana.
Incluyen los recuentos de ventanas, los registros categoría-ventana, las
aperturas observadas, cuántos registros tenían evidencia de aperturas y las
intervenciones previas en 24 horas que contó el límite de frecuencia. Para uso
general, el tiempo fuera del objetivo y el tiempo de trabajo toman el valor cero.
El orden y la validación de predictores se comparten entre entrenamiento e
inferencia en `app/ml/accumulated.py`.

La auditoría conserva los límites del período, el tramo efectivamente evaluado,
los intervalos de trabajo, el umbral y las ventanas exactas con duración,
categoría y contribución a la regla. Los identificadores internos de métricas
sirven para validar procedencia. La fila disparadora se obtiene de
`interventions.usage_metric_id`. El dataset conserva solo predictores,
etiquetas, versiones y seudónimos para agrupar y deduplicar. Se excluyen nombres
de aplicaciones, contenido, nombres, correos e identificadores de dispositivo.

## Consentimiento y retención

Los avisos vigentes de procesamiento y entrenamiento deben cubrir desde el
inicio de la ventana más antigua hasta el uso de la evidencia. El uso general
requiere la versión ampliada. El retiro de cualquiera de los dos consentimientos
elimina la evidencia del propietario. Volver al aviso de uso de alcance básico
elimina su evidencia de uso general. El borrado de cuenta elimina los registros
en cascada a través de la intervención. La retención cuenta 90 días desde el
fin de la primera ventana contribuyente. La exportación personal incluye la colección propia
`acceptance_shadow` dentro del formato existente.

El job de privacidad incluye restricciones de uso al revisar bundles privados
y borra filas de sombra al reconciliar una restauración. Una revocación, una
reducción de alcance ampliado o una eliminación posterior a la revisión de
privacidad suspende las nuevas predicciones hasta revisar la procedencia y
retirar o reentrenar el candidato que corresponda.

## Configuración y modelo autorizado

| Variable | Uso |
| --- | --- |
| `ML_SHADOW_ENABLED` | `false` por defecto. `true` habilita captura de evidencia autorizada. |
| `ML_SHADOW_MODEL_DIR` | Directorio privado de solo lectura con un candidato y su autorización. |
| `ML_SHADOW_RELEASE_SHA256` | SHA-256 de `release.json`, obtenido por un canal de confianza. |

Con la captura habilitada y sin candidato válido se guarda exclusivamente la
evidencia autorizada. El modo sombra funciona con `DETECTION_BACKEND=rules`.
El cargador usa una caché por proceso, incluidos los fallos de carga. Tras
cambiar la configuración o corregir los archivos, se reinician los procesos.

1. Cuando existan suficientes decisiones v2 concluyentes y autorizadas, preparar
   el registro privado BE-6 con procedencia verificada para cada métrica
   contribuyente. Ejecutar el exportador desde el backend en el entorno
   autorizado con `DATASET_HMAC_SECRET` y un directorio privado como salida.

   ```sh
   python -m scripts.export_training_dataset --contract acceptance-v2 \
     --data-origin verified_real --source-registry "$SOURCE_REGISTRY" \
     --source-registry-sha256 "$SOURCE_REGISTRY_SHA256" --output "$BUNDLE"
   ```

2. Emitir la revisión de privacidad BE-6, ligada al manifiesto, dataset y
   registro de procedencia. Usar los avisos de `usage_metrics_processing`,
   `usage_metrics_general` y `model_training`. El proceso verifica la
   suficiencia, los consentimientos y las restricciones de propietarios. Ajusta
   Random Forest como candidato, Logistic Regression como baseline y Dummy como
   referencia mayoritaria. Usa holdout y validación cruzada por propietario.
   El informe incluye Accuracy, precision, recall, F1, ROC-AUC y Average Precision.

   ```sh
   python -m scripts.train_acceptance_model --bundle "$BUNDLE" \
     --manifest-sha256 "$BUNDLE_MANIFEST_SHA256" --privacy-review "$PRIVACY_REVIEW" \
     --privacy-review-sha256 "$PRIVACY_REVIEW_SHA256" \
     --data-origin verified_real --output "$CANDIDATE"
   ```

3. Revisar el informe, la procedencia y las restricciones vigentes con el
   responsable autorizado. En `release.json` registrar `version` con valor
   `eunora-acceptance-shadow-release-v1`, `candidate_manifest_sha256` del
   manifiesto generado al entrenar, `consent_notice_versions`, `reviewed_at`,
   `expires_at` y `shadow_authorized: true`. Usar fechas ISO 8601 con zona,
   revisión posterior al entrenamiento y expiración dentro de los 30 días desde
   la generación del candidato. Mantener el sidecar de propietarios y la
   revisión de entrenamiento en almacenamiento privado bajo la retención BE-6.
   Configurar el runtime con `release.json`, `manifest.json`, `report.json`
   y `candidate.joblib` verificados. El release autoriza únicamente modo sombra.

Para una evaluación prospectiva, usar la relación de `acceptance_shadow` con
`interventions` y `intervention_response_events` por `intervention_id`. Leer
evidencia vigente mediante `authorized_evidence` y derivar la respuesta con
`conclusive_response`. Comparar únicamente predicciones anteriores al primer
evento de respuesta, por `model_version` y período. El holdout agrupado mide
desempeño offline. La cohorte prospectiva mide desempeño después de liberar el
artefacto, cuando ya existan resultados observables.

La auditoría provista el 7 de diciembre de 2026 indica que faltan muestras reales
elegibles. La integración y el pipeline se pueden verificar con pruebas
aisladas. El entrenamiento, la validación y la activación de un candidato real
quedan pendientes. Antes de desplegar este backend se requiere la migración
`20261207_0029`. El frontend puede conservar los contratos actuales.
