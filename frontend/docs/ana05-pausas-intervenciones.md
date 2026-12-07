# ANA05 — Pausas e intervenciones

## Contrato y presentación

- Se consultan `GET /interventions` y `GET /exercise-executions` existentes (todas las páginas de 100 elementos). No se crean ni alteran registros durante la consulta.
- Una ejecución tiene un ID propio. Si trae `intervention_id`, el historial muestra la ejecución con su origen y acceso a la sugerencia original, no dos tarjetas para la misma ocurrencia. Ejecuciones realmente distintas se conservan; se deduplican por ID, nunca por título o fecha.
- Las sugerencias sin ejecución conservan su respuesta. Una aceptada sin ejecución registrada no se considera completada. Una ejecución abandonada o activa tampoco cuenta como completada.
- Filtros: Todas (lista combinada), Pausas (ejecuciones), Sugerencias (sugerencias sin ejecución y ejecuciones vinculadas). El detalle conserva duración efectiva, utilidad cuando está presente, origen y estado, además del acceso al detalle original de la sugerencia.
- Contadores de esta semana: sugerencias por fecha de generación; aceptaciones por fecha de respuesta; pausas completadas por fecha de finalización. Se usa el calendario local, como el historial anterior. La lista completa no queda limitada a la semana. Sin API de pausas el contador de ejecuciones muestra un guion, no un cero inventado.
- Progreso mantiene el acceso al historial incluso si no hay otros registros, y distingue aceptaciones y pausas completadas; evita presentar su suma como cantidad de pausas.
- Tiempos: el aviso de registros pendientes pasa al SnackBar durante actualización manual; el estado también se puede consultar en la ayuda. Los fallos de captura y carga conservan su aviso explícito. No se muestran alertas recurrentes por las comprobaciones automáticas.

## Prueba manual (modo API)

1. Realizar una pausa desde el catálogo, por iniciativa propia. Debe aparecer una vez, con origen Por mi cuenta, y aumentar solo el contador de pausas completadas si terminó correctamente.
2. Aceptar una sugerencia sin iniciar una pausa. Debe aparecer como Aceptada, sin pausa registrada; el contador de completadas no cambia.
3. Iniciar una pausa desde esa sugerencia y completarla. En Todas debe quedar una tarjeta para esa ejecución y no una segunda tarjeta de la sugerencia. Abrir el detalle y comprobar su origen y duración.
4. Abandonar otra pausa. Debe aparecer No completada sin incrementar el contador de completadas. Comprobar los tres filtros y la actualización deslizando hacia abajo.
5. Probar sin registros y sin conexión: no se inventan elementos, y los errores muestran reintento.
6. En Tiempos, deslizar hacia abajo: el aviso de actualización aparece brevemente abajo, no dentro del contenido. Las comprobaciones automáticas no lo repiten.

## Pruebas automatizadas propuestas

`flutter analyze`

`flutter test test/features/analytics/ test/core/api_pause_executions_p11_test.dart`

No se ejecutaron en el entorno de edición (sin SDK Flutter/Dart). Validación final en emulador pendiente.
