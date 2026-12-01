# P-15: recordatorios locales Android

Base: `main` después de P-14 y el PR visual #22 (`b9a1e3b`). Se conservan sus
tipografías, imágenes y controles; no se incorporan cuentas ni P-16/P-17 completos.

La preferencia global, zona y silencio permanecen en la API existente. Los tipos
de aviso y anticipación de agenda son elecciones locales por servidor/perfil.
Perfil → Notificaciones o Recordatorios de foco permite elegirlas, pedir el permiso
Android real y abrir ajustes de canales. El permiso y la preferencia del perfil
son independientes; denegarlo conserva operativas las funciones básicas.

Las intervenciones nuevas y pospuestas solicitan aviso emergente (heads-up): un
canal nuevo usa importancia alta y API 24/25 usa prioridad alta con sonido estándar.
Los canales ya creados conservan su importancia y bloqueos; «Configurar avisos
emergentes» abre directamente el canal existente. Nunca se borra/recrea para elevar
su importancia. Android y No molestar conservan la decisión final sobre el banner.
Sin overlays, pantalla completa, push ni cambios de contrato backend.

Las intervenciones nuevas y pospuestas solicitan aviso emergente (heads-up): un
canal nuevo usa importancia alta y API 24/25 usa prioridad alta con sonido estándar.
Los canales ya creados conservan su importancia y bloqueos; «Configurar avisos
emergentes» abre directamente el canal existente. Nunca se borra/recrea para elevar
su importancia. Android y No molestar conservan la decisión final sobre el banner.
Sin overlays, pantalla completa, push ni cambios de contrato backend.

`LocalReminders` reconcilia una programación acotada desde agenda/range paginada,
preferencias, consentimiento, intervenciones y el journal confirmado de foco.
No añade peticiones POST de concesión ni transporta títulos/notas al backend o
al snapshot nativo. Las notificaciones contienen solo textos genéricos y abren
Eunora para revisar el estado actual. Antes de editar/completar/archivar/revocar/
borrar se cancela la programación anterior. Un error conserva la cancelación;
una respuesta obsoleta no puede restaurar alarmas de otro perfil/generación.

`AlarmManager.setAndAllowWhileIdle` entrega sin Flutter abierto mediante un receptor
privado, con permiso, canales, silencio, cuota y deduplicación durable. No requiere
alarmas exactas ni un nuevo servicio permanente. El snapshot admite hasta 180
ocurrencias futuras en 24 h, expira a las 24 h y necesita renovar abriendo o
sincronizando. Android puede retrasar avisos: no sustituye el reloj del foco.
Se descartan retrasos de una hora o más; no hay backfill ni avisos semanales ficticios.
La reserva antes de notificar evita duplicados, aunque un crash pueda perder un aviso.

Reinicio, actualización y cambio de zona/hora restauran el snapshot aún válido.
Al recrear Flutter, las ocurrencias ya autorizadas se leen de ese snapshot nativo
solo si conserva el mismo servidor/perfil, permiso y vigencia. Se preservan durante
su tolerancia de entrega, sin resucitar avisos cancelados ni usar el historial de entregas.
Los envíos de métricas no liberan bloqueos de otras mutaciones; la revocación de
sesión libera su propio bloqueo al terminar, también ante errores, conservando la
cancelación y el protocolo de recuperación de la credencial.
Se conservan los instantes de la zona IANA elegida; no se reinterpretan según la
zona del teléfono. Huecos/pliegues DST se omiten sin inventar una hora.
Las intervenciones nuevas se conocen al sincronizar: intervalo de un minuto con
app visible más red; sin push no se promete entrega inmediata con app cerrada.
Cambios remotos en otro cliente se conocen al sincronizar, con el límite de 24 h
del snapshot offline. La revocación local cancela antes de solicitarla al servidor.

No molestar global se configura desde Android. El modo API retira el interruptor
simulado de Preparar enfoque y no afirma silenciar otras apps. El modo demo se
conserva explícitamente como demostración.

Validación selectiva de la corrección: 74 pruebas aprobadas de cliente, sesiones,
foco, ajustes y avisos (20 P-15). Incluye los tres fallos reproducidos en la revisión:
envío simultáneo de métricas/edición, nueva sesión tras revocación y recreación de
Flutter durante la tolerancia de entrega. La evidencia anterior de 90 regresiones
API/onboarding/P-14 pertenece a la preparación inicial, no a esta nueva ejecución.
Las siete pruebas instrumentadas, suite completa, APK nuevo, lint nativo y
emuladores 24/33/36 se verifican en el CI normal del SHA corregido. Sin reutilizar
APK, modificar Gradle ni repetir manualmente el CI completo.
La validación física queda para la ronda cercana al 80%; no se solicita un dispositivo.

Ampliación de avisos emergentes: 73 pruebas selectivas Flutter aprobadas (avisos,
foco y ajustes), analyze sin incidencias, formato 288 archivos/0 cambios y YAML válido.
Dos pruebas nativas adicionales verifican canales nuevos/existentes/bloqueados,
destino de ajustes y entrega genérica idempotente para intervención/posposición.
La prueba de alarma real espera hasta 60 s e inspecciona dumpsys cada 5 s sin forzar
entrega. En API 33+, el CI revoca el permiso antes de iniciar la prueba de denegación:
revocarlo mientras corre la instrumentación mata su UID. La prueba verifica la
denegación real y elimina el snapshot previo; luego concede el permiso y mantiene
la aserción de expiración. Se ejecuta por separado en todas las APIs, sin omitirla,
con log y éxito obligatorio, además de las otras pruebas y tres repeticiones del lector.
Build, lint y estas ejecuciones nativas quedan pendientes del CI del nuevo SHA.

Contrato detallado, evidencia y límites coordinados:
[backend P-15](https://github.com/sebastiancortes98/bienestar-digital-backend/blob/codex/p15-local-reminders/docs/validacion-p15.md).
