# P-12 — Ánimo y energía persistentes

Base: `9278acf` (P-11, PR #18). Este PR se dirige a `main` y depende del backend
P-12, migración `20261110_0019`; no se fusiona automáticamente.

El modo API guarda registros por servidor/perfil en `shared_preferences`. Se mantiene
el modo local por defecto; compartir requiere elegir los números del registro tras
revisar el aviso actual del propósito independiente `wellbeing_history`. Las notas
nunca se incluyen en solicitudes HTTP y no se utilizan para entrenamiento.

Cada envío conserva UUID/payload hasta confirmar el contenido devuelto. Un reinicio
no pierde los registros ni los envíos/borrados pendientes. Reintentar no concede
consentimientos; una concesión posterior no revive la cola de otra concesión.
Se conserva la posibilidad de borrar un registro cuya respuesta de creación se perdió.

La autorización confirmada por `setConsent()` devuelve el evento nuevo o el estado
activo y vigente existente. El registro pendiente guarda su instante de concesión
y versión de aviso antes de consultar otra vez el servidor. Si esa consulta falla,
el reinicio conserva la autorización y el reintento comprueba su vigencia sin crear
otro evento. Un aviso activo pero obsoleto exige nueva aceptación y concesión; uno
activo y vigente no se duplica. Las colas anteriores sin vínculo de versión quedan
locales, sin autorizarse retroactivamente; sus notas, exportación y borrado se conservan.

Bienestar → Gestionar registros permite consultar historia remota paginada, conservar
las notas al combinar por UUID, borrar cualquier fecha y copiar JSON. La exportación
del dispositivo no necesita red. La combinada consulta primero el servidor y muestra
error si no puede completarse; las notas exigen una casilla adicional.

La configuración IANA de nuevos registros usa `EUNORA_TIME_ZONE`. El servidor conserva
90 días; el aviso lo explica antes de compartir. La retención local es hasta borrado
explícito. La exportación/borrado integral de perfil se completa en P-17.

Validación focal: 32 pruebas de persistencia/navegación/analítica y dos casos de la
pantalla de historial/exportación aprobados; análisis de archivos modificados aprobado.
El CI estándar del SHA final ejecutará la suite completa y la compilación Android.
No se hicieron pruebas físicas ni se reutilizaron APK antiguos. CI final pendiente;
no se espera ni se consulta periódicamente durante esta entrega.
