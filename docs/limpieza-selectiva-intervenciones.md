# Restauración y limpieza selectiva de Eunora

## Base y alcance

El ZIP limpio (7) estaba en la revisión de base de datos `20261112_0023`; la copia anterior (4)(1), verificada íntegra e idéntica a (4), estaba en `20261207_0030`. Se recuperó la base anterior y se aplicaron en orden los parches de intervenciones hasta Defensa_Boton_Unico, excluyendo la alternativa de 35 archivos con migración 0031. Los 1067 archivos íntegros recuperables de (5) coincidieron con la reconstrucción (excepto metadatos generados de plugins). No fue posible recuperar el resto del ZIP truncado.

## Limpieza

- `eunora_app.dart` y `api_settings.dart`: restaurados exactamente desde la versión (4), sin activar la preferencia global `notifications_enabled` automáticamente por un permiso de Android ya concedido. Se conserva el interruptor explícito en Perfil → Notificaciones.
- `local_reminders.dart`: restauradas las condiciones originales de coordinación con Enfoque y la programación completa de agenda/objetivos. Se elimina la sustitución de una programación por una lista parcial en caso de fallo. Se mantienen la consulta en segundo plano, revalidación Android por ID, deduplicación, personalización y límites originales de entrega.
- `api_settings_test.dart`: regresión para impedir la activación global implícita.

## Conservado

Notificación nativa con sonido/vibración, respuestas, detalle rediseñado, alerta interna retirada, único botón de solicitud desde Inicio, registro real cuando hay una métrica disponible y alternativa local identificada. La alternativa local no aporta evidencia al entrenamiento ni crea una intervención real en el backend. Su posposición no programa otro aviso. Se mantiene la integración existente con el servicio de captura para sincronizar en segundo plano; no se garantiza entrega si Android finaliza el proceso.

No se añaden permisos, dependencias, servicios externos ni migraciones sobre (4). La versión (7) sí requiere recuperar las siete migraciones existentes 0024–0030. No se cambian las reglas de detección, el modelo de datos ni los umbrales respecto de (4); el backend conserva los cambios anteriores necesarios para las solicitudes manuales, con su exclusión del entrenamiento.

## Validación

Se analizaron sintácticamente 286 archivos Python, se compararon los 15 mensajes fijos Kotlin/Python y se verificó byte a byte el manifiesto, dependencias, modelos, reglas de detección, configuración, onboarding y migraciones contra (4). Las pruebas backend focalizadas no llegaron a ejecutarse por falta de `psycopg` en el entorno. Flutter/Android no están disponibles aquí. Ejecutar el conjunto de pruebas en el entorno local y comprobar entrega automática en segundo plano, permisos, agenda y enfoque.

Extraer en una carpeta vacía para evitar duplicados de recursos Android. No se incluyen `.env` ni datos de la base de datos ni rutas locales del SDK. Reutilizar la configuración existente sin borrarla.
