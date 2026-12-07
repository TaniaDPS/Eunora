# BE-6 — Pipeline offline de aceptación

BE-9 añade `rules-general-v1`: sus decisiones acumuladas se excluyen explícitamente
como `accumulated_evidence_unavailable`. No amplía el contrato de features,
contextos, entrenamiento ni carga operativa del contrato v1. Véase [motor general](general-usage-rules.md).

BE-7 incorpora el contrato v2 para las nuevas decisiones acumuladas de foco y
uso general. [Modo sombra BE-7](be7-ml-shadow-mode.md)

## Diagnóstico e inspección

Base actualizada antes de crear la rama: `origin/develop`, commit auditado
`afa172ef5dd28f6a4a37e35a2534305cf39b628a`. El árbol estaba limpio.

La auditoría aportada del 3 de diciembre de 2026 describe PostgreSQL 16.15,
`eunora_staging`, revisión `20261130_0025`, 18 perfiles, siete cuentas, 37 sesiones
y 44 métricas de cuatro propietarios. Hay 34 con cobertura completa, 10 incompleta,
28 sin versión de features y 16 con features v1; 10 exclusiones por contexto y tres
por features inválidas. Solo tres métricas de dos propietarios tienen snapshots,
todos con cobertura completa. Uno se vincula a `INTENTIONAL_USE`; ninguno a una
aceptación ni a feedback. Doce perfiles tienen ambos consentimientos actuales
`consent-v1`, pero autorización histórica y procedencia siguen pendientes.
La evidencia es insuficiente para entrenar/evaluar un modelo fiable. Son cifras
documentales suministradas, nunca constantes de elegibilidad. Este PR no consultó
Railway ni entrenó con sus datos.

Se revisaron `dataset.py`, `candidate.py`, `export.py`, `training.py`, `artifact.py`,
CLI de extracción, servicios de métricas, consentimiento, respuestas, privacidad,
retención y `rules-session-v1`, configuración, documentación y pruebas existentes.
El contrato histórico mezcla aceptación/utilidad/corrección; su extractor no exige
cobertura explícita. BE-2 puede decidir con múltiples métricas mientras persiste
un snapshot individual. No hay una columna de procedencia real acreditada.

Se reutilizan allowlist y validación de features, HMAC de propietarios, resolución
versionada de consentimiento, publicación de bundles, controles de calidad,
particiones agrupadas, parámetros y pipelines RF/LR, ajuste exclusivo en training
y validación estructural RF. Se amplían exportación y helpers de entrenamiento.
Se añaden contratos, extractor y CLI específicos de aceptación. Permanecen
semánticamente intactos `is_divergent`, el extractor histórico por defecto y el
runtime de artefactos v1. No cambia el comportamiento operativo de BE-1/BE-2/BE-4.

## Contratos y etiquetas

| Elemento | Versión o nombre |
| --- | --- |
| Etiqueta | `intervention_accepted` |
| Objetivo | `eunora-acceptance-target-v1` |
| Dataset | `eunora-acceptance-dataset-v1` |
| Evidencia individual | `individual-metric-v1` |
| Features reutilizadas | `eunora-divergence-features-v1` |
| Taxonomía | `categories-provisional-v1` |
| Artefacto candidato | `eunora-acceptance-rf-artifact-v1` |
| Procedencia | `eunora-source-registry-v1` |
| Revisión de privacidad | `eunora-offline-privacy-review-v2` |

El nombre histórico de features identifica las mismas 16 variables, no el objetivo.
El dataset nuevo no contiene `is_divergent`. El runtime histórico rechaza su
artefacto incluso con hash correcto. BE-6 no añade un loader operativo nuevo.

Positiva: `ACCEPTED` explícito. Negativas: `REJECTED` explícito o `INTENTIONAL_USE`,
entendidos como no aceptación. Se reproduce todo el historial mediante
`validate_intervention_transition`, desde `PENDING`, comprobando propietario,
orden temporal estricto, aplazamientos, estado final y timestamps persistidos.
Historias ausentes, empatadas, incompatibles o posteriores al corte se excluyen.
`PENDING`, `POSTPONED` sin resolución y `DISMISSED` no son negativos.

Utilidad y falsos positivos permanecen separados en sus tablas y no etiquetan
aceptación. Una aceptación puede acompañarse de utilidad negativa. La población
está condicionada a elegibilidad por reglas, entrega y respuesta concluyente;
hay sesgo de selección. No se predice causalmente necesidad, utilidad, efectividad
ni divergencia general.

## Elegibilidad y evidencia BE-2

Se exige propietario existente, `coverage_complete IS TRUE`, snapshot íntegro,
versiones compatibles, contexto coherente del mismo propietario e intervención
vinculada con metadatos individuales conocidos (`rules`, `rules-v1.1`), elegibilidad
persistida, historial concluyente, ambos consentimientos y procedencia acreditada.
Se contrastan snapshot y columnas de captura sin recrear zona horaria histórica.
No se reconstruyen snapshots ni se inventan observaciones. Se conserva la
codificación v1 de `opening_count=None` con indicador de ausencia y cero estructural.
Scores, decisiones y respuestas nunca entran como predictores;
`divergence_detected` comprueba solamente elegibilidad histórica.

Se excluye payload duplicado por propietario y evidencia HMAC duplicada. Features
iguales de capturas distintas pueden ser legítimas y no se eliminan por similitud.
`rules-session-v1` y sesiones `focus-v1` sin evidencia acumulada adecuada se excluyen
como `accumulated_evidence_unavailable`. Una respuesta no se asigna al último
snapshot como si representara toda la sesión. No se modifican umbrales, categorías,
frecuencias, reglas ni comportamiento BE-2; no se introduce migración acumulada.

## Procedencia, autorización y retirada

Se inspeccionaron `scripts/demo/seed_demo_account.py` (cuenta configurable y reemplazo
de historial), `scripts/load_smoke.py` y fixtures. Cuenta registrada, UUID,
consentimiento y entorno Railway no acreditan origen real. Debe revisarse cada
métrica, incluidas cuentas demo y escrituras ajenas a captura real.

Entrada privada revisada externamente, fuera de Git (marcadores ilustrativos):

```json
{
  "version": "eunora-source-registry-v1",
  "entries": [{
    "metric_id": "<UUID interno revisado>",
    "payload_fingerprint": "<64 caracteres hexadecimales>",
    "origin": "verified_real",
    "review_reference": "referencia-opaca-sin-datos-personales"
  }]
}
```

Se vincula revisión a UUID y fingerprint. Sin entrada compatible se excluye.
`synthetic` solo se acepta cuando la extracción se solicita explícitamente como
sintética; no se mezclan orígenes. Es una atestación humana confiable, no una prueba
automática de realidad. Su hash debe recibirse por un canal de confianza.
UUID originales quedan en esta entrada restringida, nunca en dataset/informe.

Se reutilizan `latest_consent_event`, `resolve_consent_state` y versiones exigidas
por `current_notice_version`. Se evalúan `usage_metrics_processing` y `model_training`
al capturar en servidor y al extraer. Revocar cualquiera entre captura y extracción
invalida esa captura aunque después se reactive. Una captura posterior a una
renovación válida sí puede ser elegible. Autorización histórica no demostrable
con las versiones requeridas se excluye conservadoramente.

La extracción usa `REPEATABLE READ, READ ONLY`, sin autoflush ni SQL echo.
Conserva conteos y motivos agregados. Propietarios usan HMAC existente; evidencia
usa otro dominio HMAC. No exporta UUID, emails, nombres, mensajes ni credenciales.
HMAC y `subject_digest` siguen siendo pseudónimos sujetos a acceso restringido.

El bundle contiene JSONL, manifiesto y `provenance.private.json`, con el mapeo
restringido existente de `subject_digest` a grupo HMAC. SHA-256 cubre dataset y
procedencia; un hash confiable del manifiesto protege contratos/metadatos.
El entrenador revalida campos, tipos, versiones, agregados, integridad, propietarios,
procedencia y duplicados; rechaza claves inesperadas y JSON con claves duplicadas.

Antes de cada corrida, un operador debe revisar revocaciones de ambos tipos y
eliminaciones, y emitir una autorización privada ligada al dataset:

```json
{
  "version": "eunora-offline-privacy-review-v2",
  "manifest_sha256": "<hash del manifiesto exacto revisado>",
  "dataset_sha256": "<hash del dataset>",
  "source_registry_sha256": "<hash del registro de procedencia>",
  "consent_notice_versions": {
    "usage_metrics_processing": "consent-v1",
    "model_training": "consent-v1"
  },
  "reviewed_at": "<UTC posterior a extracción>",
  "expires_at": "<fin UTC de autorización para esta corrida>",
  "authorized": true,
  "restricted_subjects": ["<subject_digest revocado/eliminado si existe>"]
}
```

Usar versiones realmente aplicables. Lista vacía solo si la revisión efectiva no
encuentra restricciones. Se exige hash confiable, concordancia del manifiesto exacto,
dataset/registro/versiones, vigencia temporal y ausencia de sujetos afectados.
El manifiesto vincula el hash de `provenance.private.json`, por lo que la autorización
también protege sus asociaciones privadas. Otro manifiesto, aunque tenga las mismas
filas y registro fuente, necesita una nueva revisión; una rotación de claves no
autoriza reinterpretar asociaciones previas. Las revisiones v1 o sin
`manifest_sha256` se rechazan y deben reemitirse como v2, sin fallback.
La autorización debe
cubrir la corrida y se comprueba también al publicar. Los hashes autentican bytes
de fuente confiable, no la veracidad de la atestación. El proceso offline no descubre
revocaciones posteriores mientras entrena; emitir y retirar autorizaciones sigue
siendo responsabilidad del operador, sin autorización permanente implícita.

Una restricción exige retirar del uso el bundle afectado y sus artefactos
descendientes, revisar trazabilidad y reextraer/reentrenar con datos autorizados.
Si falta trazabilidad se descarta conservadoramente su elegibilidad. Los candidatos
conservan sidecar privado y hashes de dataset/manifiesto/informe/modelo.
`bundle_retention.py` mantiene su alcance sobre bundles enrolados; no se ejecuta
ni amplía para borrar modelos. La retirada de artefactos requiere revisión manual
y un futuro registro de promoción. No se activa automatización destructiva.

## CLI offline y evaluación

Desde `backend/`, con dependencias y entorno autorizado. Rutas nuevas, privadas
y externas al repositorio completo. `DATASET_HMAC_SECRET` se suministra por entorno
seguro (mínimo 32 bytes), nunca como argumento. Son instrucciones futuras;
BE-6 no ejecuta extracción contra Railway.

```text
python -m scripts.export_training_dataset --contract acceptance-v1 --source-registry <registro-privado.json> --source-registry-sha256 <hash-confiable> --data-origin verified_real --output <bundle-privado-nuevo>
python -m scripts.train_acceptance_model --bundle <bundle-privado> --manifest-sha256 <hash-confiable-manifiesto> --privacy-review <revision-privada.json> --privacy-review-sha256 <hash-confiable-revision> --data-origin verified_real --validate-only
python -m scripts.train_acceptance_model --bundle <bundle-privado> --manifest-sha256 <hash-confiable-manifiesto> --privacy-review <revision-privada.json> --privacy-review-sha256 <hash-confiable-revision> --data-origin verified_real --output <candidato-privado-nuevo>
```

Para pruebas controladas usar `--data-origin synthetic` en ambos comandos y entradas
sintéticas. La extracción conserva `legacy-v1` por defecto; el entrenador nuevo lo
rechaza. Cambiar el nombre de la etiqueta de un dataset antiguo no lo hace válido.

`--allow-incomplete` conserva un bundle diagnóstico íntegro, sin eludir controles
del entrenador. Códigos: 2 rechazo controlado/insuficiencia; 1 fallo genérico;
0 validación/entrenamiento completado. El rechazo emite diagnóstico JSON por stdout
y no crea candidato. Puede conservarse ese diagnóstico de forma privada.
`--validate-only` comprueba particiones sin ajustar estimadores.

Se exigen muestras, ambas clases y propietarios por clase suficientes para holdout
y CV. Los conteos por defecto derivan de cinco folds más holdout; no garantizan
calidad científica. Además se verifica una partición agrupada válida mediante la
búsqueda determinista acotada existente. Holdout y cada fold contienen ambas clases
y propietarios disjuntos. Nunca se rebajan automáticamente esos controles.

DummyClassifier mayoritario, LogisticRegression y RandomForestClassifier comparten
filas y particiones. Transformaciones se ajustan solo en training. RF sigue siendo
candidato fijo; se ajusta con propietarios de training, sin refit de holdout ni
selección de ganador con ese holdout. Se registran semillas y parámetros congelados.

Se reportan accuracy, precision, recall, F1, ROC-AUC y Average Precision por fold
y holdout, matrices de confusión, clases y propietarios por clase/partición.
CV incluye media y desviación estándar poblacional. AP es la suma no interpolada
de precision ponderada por incrementos de recall de `average_precision_score`,
no el área trapezoidal PR. Precision sin positivos predichos es `null`, al igual
que sus agregados si algún fold es indefinido. Ambas clases obligatorias evitan
ROC-AUC/recall indefinidos. No se inventan resultados favorables.

Salida: `candidate.joblib`, `report.json`, `manifest.json`, `provenance.private.json`.
Incluye contratos, fechas, Python/scikit-learn/joblib, parámetros, controles,
particiones, hashes y limitaciones. Con iguales bytes/orden/versiones/semillas,
particiones y métricas son reproducibles; fecha y serialización comprimida no
prometen identidad binaria entre entornos. La publicación es de directorio completo
y no sobrescribe destinos existentes. No se deserializa ningún modelo de entrada.
Joblib requiere procedencia y hash confiables antes de cualquier carga futura.
Todo candidato lleva `operational_activation_allowed=false`; resultados sintéticos
se identifican y no acreditan rendimiento real.

## Verificación y pendientes

Pruebas nuevas: etiquetas/ambigüedad/aplazamientos/feedback separado; cobertura;
snapshots/versiones/contexto; ambos consentimientos ausentes, obsoletos, tardíos,
revocados y reactivados; origen desconocido/sintético; exclusión acumulada;
duplicados; insuficiencia; agrupamiento sin fuga; tres modelos; reproducibilidad;
AP; manifiestos/autorización/vencimiento; rechazo del runtime; ningún candidato
ante insuficiencia. Solo fixtures sintéticos, también en PostgreSQL.

```text
python -m ruff check app scripts alembic tests
python -m ruff format --check app scripts alembic tests
python -m mypy app scripts/train_acceptance_model.py scripts/export_training_dataset.py
python -m alembic heads
python -m pytest tests/test_acceptance_dataset.py tests/test_acceptance_training.py tests/test_ml_training.py tests/test_ml_dataset.py tests/test_training_dataset.py tests/test_random_forest.py tests/test_session_offtask.py tests/test_focus_multiblock_context.py tests/test_detection.py tests/test_consent_versioning.py tests/test_privacy_lifecycle.py -q --tb=short
```

Integración en una shell PowerShell dedicada, desde `backend/`, con Docker Linux:

```powershell
$env:APP_ENV = 'test'
$env:RUN_INTEGRATION = '1'
$env:DATABASE_HOST = '127.0.0.1'
$env:POSTGRES_DB = 'eunora_refactor_test'
$env:TEST_POSTGRES_DB = 'eunora_refactor_test'
$env:POSTGRES_USER = 'eunora_local'
$env:POSTGRES_PASSWORD = [Guid]::NewGuid().ToString('N')
$dockerEndpoint = 'npipe:////./pipe/dockerDesktopLinuxEngine'
$env:EUNORA_POSTGRES_CONTAINER = (docker --host $dockerEndpoint run --rm -d --tmpfs /var/lib/postgresql/data -p 127.0.0.1::5432 -e POSTGRES_DB -e POSTGRES_USER -e POSTGRES_PASSWORD postgres:16-alpine).Trim()
try {
    $env:DATABASE_PORT = (docker --host $dockerEndpoint port $env:EUNORA_POSTGRES_CONTAINER 5432/tcp).Trim().Split(':')[-1]
    for ($attempt = 0; $attempt -lt 60; $attempt++) {
        docker --host $dockerEndpoint exec $env:EUNORA_POSTGRES_CONTAINER pg_isready -U $env:POSTGRES_USER -d $env:POSTGRES_DB *> $null
        if ($LASTEXITCODE -eq 0) { break }
        Start-Sleep -Seconds 1
    }
    if ($LASTEXITCODE -ne 0) { throw 'PostgreSQL efimero no esta listo' }
    python -m pytest tests/integration/test_acceptance_pipeline.py -q --tb=short
} finally {
    docker --host $dockerEndpoint stop $env:EUNORA_POSTGRES_CONTAINER
}
```

El guard existente comprueba imagen, tmpfs, loopback y propiedad del puerto;
rechaza `DATABASE_URL` y overrides externos. La fixture BE-6 crea el esquema ORM
en un schema privado aleatorio dentro del PostgreSQL 16 efímero y exige ausencia
de `alembic_version` en ese schema. Así no comparte tablas ni depende del orden
de las pruebas de migración existentes.
No aplica migraciones. `alembic heads` verifica estáticamente `20261130_0025`;
no se ejecuta upgrade/downgrade/check contra una base persistente. Resultados
concretos de la entrega, archivos y SHA final se registran en el PR.

Resultados de la implementación inicial, hasta el commit auditado `05efacb`
(las corridas se solapan; no deben sumarse):

| Comprobación | Resultado real |
| --- | --- |
| Regresiones focalizadas: ML, reglas, BE-1/BE-2, consentimiento y privacidad | 885 passed, 38.37 s |
| Reverificación final: aceptación, extracción histórica y artefactos/runtime | 279 passed, 11.94 s |
| PostgreSQL 16 desechable: extracción, relaciones y consentimientos | 18 passed, 3.20 s |
| Ruff | Sin errores |
| Formato Ruff | 247 archivos conformes |
| Mypy | 123 archivos sin errores |
| Alembic heads | `20261130_0025`, sin migraciones aplicadas |

La primera ejecución PostgreSQL detectó un error de limpieza en la fixture nueva:
rollback expiraba el objeto ORM antes de leer su ID. Se conservó el ID antes de
rollback y las corridas posteriores pasaron; no requirió cambios de esquema ni
alterar la extracción. No se ejecutó repetidamente la suite completa del backend.

BE-7 necesita captura fiable de evidencia acumulada disponible al decidir:
ventanas aceptadas, intervalos de trabajo/pausa, versiones timing/taxonomía,
segundos observados y fuera de objetivo entre categorías, cobertura/duración
efectiva, contadores y horizonte de sesión, consentimiento/procedencia y corte
anterior a intervención. Scores, umbrales y respuestas seguirán separados de X.
La persistencia y migración de ese contrato quedan diferidas.

También faltan cohortes reales autorizadas, diversidad/suficiencia científica,
evaluación prospectiva temporal compatible con propietarios disjuntos, calibración,
criterios de promoción, registro de retiradas e integración operativa. Las filas
minimizadas v1 no exportan timestamps de captura; no se afirma separación temporal
prospectiva. No se afirma superioridad de RF por puntuaciones sintéticas.

Estado: pipeline implementado; modelos ajustados solo con fixtures en pruebas;
ningún modelo validado con datos reales; ningún nuevo modelo operativo.
Random Forest **no fue activado en Railway**. Sin despliegues, acceso a PostgreSQL
de Railway, cambios de CI, migraciones ni impacto en frontend o APIs actuales.

## Corrección focalizada del PR #7 — revisión P2

Sobre `05efacb64cb0ff5080f0a950fc2d0fe235927cbf`, sin otra rama ni otro PR:

- El extractor compara la duración usando exactamente la truncación del productor:
  `int((window_end - window_start).total_seconds())`. Una ventana positiva de
  1200,75 segundos concuerda con columna y snapshot de 1200. No hay tolerancias,
  redondeos ni cambios en `metrics.py`. Se mantienen los controles de integridad,
  ratios, contexto y captura; se rechazan discrepancias reales, límites iguales
  o invertidos y fin posterior a captura.
- Se confirmó que autorizar solo hashes de filas y registro fuente permitía
  reutilizar una revisión con otro manifiesto de iguales filas pero asociaciones
  privadas diferentes. La revisión v2 exige `manifest_sha256` y lo contrasta con
  los bytes exactos verificados del manifiesto; su `provenance_sha256` vincula
  transitivamente el sidecar. Las revisiones v1 o sin vínculo se rechazan. Ni una
  rotación de claves ni otro hash de manifiesto confiable permiten reutilizar
  una revisión anterior: el bundle nuevo debe revisarse expresamente.

Las pruebas temporales incluyen segundos enteros, fracciones de un microsegundo
y cercanas al siguiente segundo, desacuerdos entre timestamps/columna/snapshot
y ventanas inválidas. Dos casos PostgreSQL recorren la API real de sesión,
consentimiento, intención, métricas y respuesta humana simulada; verifican lo
persistido desde una nueva sesión DB y luego ejecutan el extractor. No construyen
manualmente métricas ni snapshots. También comprueban rechazo HTTP 422 de ventanas
iguales/invertidas. Todo usa datos sintéticos y un schema privado desechable.

La regresión de privacidad conserva las mismas filas y registro fuente, cambia
asociaciones del sidecar, actualiza su hash en otro manifiesto y demuestra que
la revisión original se rechaza. El bundle alternativo pasa los demás controles
solo después de una nueva revisión vinculada a su manifiesto. Las pruebas negativas
previas mantienen su vínculo actualizado para seguir verificando sus causas
originales, no quedar ocultas por el control nuevo.

Comprobaciones ejecutadas solo para esta corrección:

| Comprobación | Resultado |
| --- | --- |
| `pytest tests/test_acceptance_dataset.py tests/test_acceptance_training.py -q --tb=short` | 71 passed, 7.09 s |
| PostgreSQL 16: `tests/integration/test_acceptance_pipeline.py` | 20 passed, 3.88 s |
| Ruff | Sin errores |
| Ruff format | 247 archivos conformes |
| Mypy app y CLIs | 123 archivos sin errores |

No se repitieron las 885 pruebas previas. Sin migraciones, cambios de CI,
frontend/BE-1/BE-2/BE-4, acceso a Railway, activación de RF ni implementación BE-7.
