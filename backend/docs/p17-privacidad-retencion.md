# P-17: exportación, borrado y retención

Implementación para revisión; no certifica el 90%, producción ni pruebas físicas.
Email y Google siguen pendientes para una entrega posterior.
P-16 integrado en backend #50 y frontend #24.

## Contratos

- GET /api/v1/profiles/me/export: Bearer del propietario, versión
  eunora-profile-export-v1 y Cache-Control: no-store. Transacción PostgreSQL
  REPEATABLE READ y READ ONLY para las 21 colecciones y cabecera del perfil.
  Más de 50.000 filas por colección produce 413 sin archivo parcial. Incluye
  archivados e historial, nunca tokens/hashes, fingerprints o procedencia ML.
- DELETE /api/v1/profiles/me mantiene el contrato anterior. X-Deletion-Key es
  opcional: secreto independiente aleatorio, del que solo se conserva el hash.
  Recibo, digest privado y cascada se confirman en la misma transacción.
  Se reutilizan DeletionReceipt y ConsentEvent, sin una tabla adicional.
- GET /api/v1/privacy/deletion-receipt requiere esa clave en cabecera, sin Bearer.
  Solo devuelve recibo, fecha y mensaje, sin perfil. Falta de clave: 401;
  inválida: 422; desconocida/vencida: 404. Respuestas sin caché. Plazo: 30 días.

Flutter persiste la marca en el almacén seguro antes del DELETE, bloquea tráfico,
detiene captura y avisos. Una respuesta perdida se reconcilia con el recibo;
404 permite repetir DELETE con la credencial original. Nunca crea otro perfil
ni concede consentimientos. La confirmación remota se persiste antes de limpiar:
un fallo local puede terminarse sin red. No hay éxito hasta completar ambos pasos.
Conservar la instalación mientras se resuelve. Pasados 30 días, sin recibo y con
credencial inválida, permanece incierto; no se inventa confirmación.

Se limpian particiones propias, colas/versiones, textos/notas, memoria, identidad
local, agregados Android y alarmas, conservando otros servidores/perfiles.
Android deshabilita backup/transferencia automática. Archivos exportados
voluntariamente a otra ubicación quedan bajo control de la persona.

La copia eunora-device-export-v1 reúne servidor e historial numérico local.
Textos/notas se agregan solo mediante casilla inicialmente desmarcada, sin
transmitirlos por HTTP. Usa selector Android o copia explícita al portapapeles.
No reutiliza el exportador de entrenamiento.

## Retención operativa

| Datos | Plazo |
| --- | --- |
| Métricas/snapshots, foco terminado/eventos, pausas terminadas y bienestar | 90 días |
| Candidatos, backups administrados y recibos recuperables | 30 días |
| Objetivos, hábitos, otros registros y textos | Hasta eliminación explícita |
| Digest mínimo privado del recibo y retiros en ConsentEvent | Mientras existan backups/modelos que reconciliar |

No se borran ejecuciones activas. Cascadas y SET NULL conservan las relaciones
definidas en el esquema. Migración 20261112_0022 sin backfill histórico.

Ejecutar diariamente con credenciales restringidas contra la base configurada:

    python -m scripts.privacy_maintenance

--bundle-root /ruta/privada requiere marca .eunora-private-bundles. Retira bundles
completos por edad/procedencia; ante restricciones retira conservadoramente los
antiguos sin procedencia. No borra modelos. Publicación atómica de dataset,
manifest y provenance.private.json privado: digest del UUID aleatorio y grupo
seudónimo. Nunca publicar ese sidecar ni entregarlo en la API.

--backup-root /ruta/backups requiere marca .eunora-private-backups. Cada dump se
inscribe en nombre.backup.json con file (nombre simple), generated_at ISO con
zona y sha256. Solo elimina dumps inscritos, sin symlinks, contenidos en la raíz
y sin modificaciones al superar 30 días. Los no inscritos no se tocan y
**no quedan cubiertos**: el operador debe inscribir todos y fijar expiración de
réplicas externas. P-18 debe acreditar programación/despliegue y operación real.
No se limpiaron datos o backups reales en esta implementación.

## Retirada ML y restauración

El retiro de entrenamiento reutiliza ConsentEvent. La extracción excluye
métricas anteriores incluso tras nueva concesión; el borrado elimina métricas
y etiquetas por cascada. Retirar bundles afectados con el comando anterior.
**Revocar o borrar no desentrena un modelo existente.**

Random forest se abstiene con privacy_review_required ante restricciones posteriores
a DETECTION_PRIVACY_REVIEWED_AT, o cualquiera si no hay fecha. El operador revisa
procedencia, retira o reentrena/evalúa, fija hash/versionado y solo entonces esa
fecha. Las reglas continúan. No hay dataset real ni reentrenamiento certificado.

Conservar el ledger cifrado, restringido e **independiente del backup**:

1. Detener ingreso de escrituras y tomar el ledger más reciente con
   --export-ledger /ruta-externa/ledger.json, fuera del repo y de expiración de dumps.
2. Restaurar en cuarentena sin clientes; migrar a head. No levantar API, inferencia
   ni exportadores.
3. --restore-ledger /ruta-externa/ledger.json --confirm-quarantined-restore exige
   versión 1 de las últimas 24 horas. No sustituye usar **el último** ledger con
   ingreso detenido; no es posible inferir restricciones de un backup antiguo.
4. Se eliminan perfiles tombstonados, revocan todas las credenciales restauradas y
   consentimientos de procesamiento, entrenamiento y bienestar de los restantes.
5. Retirar bundles/backups y revisar modelos; verificar en base aislada antes de
   autorizar servicio. Ledger perdido/antiguo/inválido bloquea la restauración.

No se recuperan automáticamente sesiones antiguas ni trasladan colas.

## Validación local

- 386 casos unitarios afectados revisados: 385 aprobados en el bloque principal
  y el caso temporal restante aprobado tras su corrección puntual; nueve casos
  de esa corrección/privacidad aprobados. No se repitió el bloque completo.
- Tres pruebas PostgreSQL P-17 aprobadas, con upgrade/downgrade de la cadena.
  Upgrade a head y Alembic check: sin diferencias respecto de los modelos.
- Ruff y formato de los archivos cambiados, mypy sobre app e inventario OpenAPI
  aprobados. Inventario: 87 operaciones, 84 protegidas y tres públicas.
- Suite completa, cobertura y PostgreSQL completo se ejecutan una vez en el CI
  normal del PR; su resultado queda pendiente hasta revisión posterior.
