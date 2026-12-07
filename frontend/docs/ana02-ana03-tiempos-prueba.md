# ANA02 / ANA03 — Primera revisión de Tiempos (6 de diciembre)

## Cambios
- Selector común con Bienestar (Hoy, Esta semana, Este mes, Personalizar), sin separación entre segmentos. Se conservan las claves de pruebas y el selector de fechas del modo API.
- Ayuda `?` en el encabezado de Tiempos. El botón permanece fuera del scroll; conserva la explicación sobre el uso observado.
- Actualizar vuelve a consultar consentimiento/captura, espera el intento elegible de envío y recarga el reporte del período elegido. Los envíos posteriores confirmados también actualizan el reporte.
- Se muestra la última generación del reporte en la zona IANA del reporte, no la hora de la última lectura de Android. Los mensajes distinguen permiso, consentimiento, pausa, espera, fallos y ausencia de datos. El uso observado puede ser parcial.
- El filtro recreativo comienza desactivado para que se pueda comprobar cualquier categoría de uso observado. No altera la clasificación ni las reglas de intervención. Las barras sin datos no se colorean.
- Sin cambios en capturador Android, API productiva, esquema, migraciones ni ML. La activación general sigue siendo optativa. No se insertan datos ficticios en cuentas reales.

## Prueba sintética aislada

Desde `backend` (PowerShell):

```powershell
docker compose exec -e APP_ENV=test -e RUN_INTEGRATION=0 api python -m pytest tests/test_analytics.py tests/test_general_usage.py -q -k "ana02_controlled"
```

La prueba de agregación recibe tres categorías de una ventana de 300 s: redes sociales 120 s, videos 60 s, estudio 90 s (total 270 s = 4 min 30 s), además de una repetición que no debe duplicar el tiempo. La prueba HTTP usa una base SQLite en memoria y verifica recepción, incremento de 270 s en el reporte y aislamiento de otro perfil. Estos datos no son visibles en la app real ni demuestran por sí solos captura Android.

## Prueba de uso real en el emulador

1. En el `backend/.env` local, cambiar o agregar `GENERAL_USAGE_CAPTURE_ENABLED=true` (una sola definición). No activar en producción sin aprobación del aviso ampliado. Desde backend ejecutar `docker compose up -d --build api` y comprobar `docker compose ps`. No borrar volúmenes.
2. Desde frontend lanzar `flutter run --dart-define=EUNORA_DATA_MODE=api --dart-define=EUNORA_API_BASE_URL=http://10.0.2.2:8000/api/v1`.
3. Usar un perfil de prueba; en Perfil > Privacidad y permisos conceder acceso de uso y notificaciones en Android, y aceptar expresamente `Autorizar uso cotidiano`. Si la captura se encuentra pausada, reanudarla desde Datos y privacidad. No es necesario autorizar entrenamiento. El permiso de Android por sí solo no habilita el contexto cotidiano.
4. Entrar a Analítica > Tiempos > Hoy, desactivar el filtro recreativo si está activo y pulsar Actualizar. Anotar la cifra inicial. Abrir Chrome u otra app externa durante 3–4 minutos con la pantalla activa; volver a Eunora. Evitar cambiar de perfil, cerrar forzosamente la app o cruzar medianoche.
5. Pulsar Actualizar, dejar que se confirmen las ventanas (puede tardar varios minutos por agrupación, límite de envío y cobertura) y comprobar que el total observado y alguna categoría aumentan. No esperar exactamente el cronómetro: se excluye Eunora, pantalla apagada y períodos ambiguos. Si no hay nuevos datos, revisar los diagnósticos de captura/envío de Perfil > Datos y privacidad. Una ventana persistida no garantiza que cubra todo el día.
6. Desde la carpeta backend, consultar la base local **solo de lectura**. Si el usuario y la BD son `eunora_local` (ajustar según `.env`):

```powershell
docker compose exec db psql -U eunora_local -d eunora_local -c "SELECT profile_id, window_start AT TIME ZONE 'America/Santiago' AS inicio_local, window_end AT TIME ZONE 'America/Santiago' AS fin_local, context_type, observed_category, observed_duration_seconds, coverage_complete FROM usage_metrics WHERE window_end >= now() - interval '20 minutes' ORDER BY window_end DESC LIMIT 30;"
```

Verificar el identificador del perfil de prueba y que `context_type=general_usage_v1` aparece fuera de Enfoque. Si aparecen filas y no se visualizan, investigar el GET de analítica, período/zona, cobertura y filtro. Si no aparecen filas pero hay ventanas observadas en Perfil, investigar el uploader y la autorización. Si tampoco hay ventanas observadas, investigar el acceso/lector Android y el servicio.

Para un teléfono físico, con depuración USB y ADB, puede usarse `adb reverse tcp:8000 tcp:8000` y ejecutar Flutter con `http://127.0.0.1:8000/api/v1` en lugar de `10.0.2.2`.

## Validación

```powershell
flutter analyze
flutter test test/features/analytics/analytics_times_ana02_test.dart test/features/analytics/analytics_times_page_test.dart --reporter expanded
```

En el entorno de edición se ejecutó `APP_ENV=test python -m pytest tests/test_analytics.py -q`: 13 pasaron. La prueba HTTP nueva no pudo ejecutarse por falta de psycopg. Flutter/Dart/ADB y Docker no están disponibles aquí. Se detectaron pruebas antiguas del panel que esperan el diseño anterior (selector separado Uso de apps/Enfoque, bloques de comparación y otros textos que el panel de la base ya no tiene); se deben revisar aparte al ejecutar la suite completa. La prueba física sigue pendiente.
