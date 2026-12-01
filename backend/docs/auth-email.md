# Acceso por correo y estabilización de foco

Extensión solicitada el 12 de noviembre de 2026, previa a la entrega P-19/P-20.
Google/Firebase quedan fuera por instrucción del usuario.

| Endpoint | Comportamiento |
| --- | --- |
| POST `/api/v1/auth/register` | Requiere sesión actual y vincula correo/contraseña a ese perfil, conservando datos y consentimientos. Repetir el mismo registro es recuperable. |
| POST `/api/v1/auth/login` | Verifica credenciales y devuelve sesión del mismo perfil. `client_session_token` se conserva antes del HTTP para recuperar una respuesta perdida sin duplicar sesiones. |
| GET `/api/v1/auth/me` | Devuelve únicamente perfil y correo de la cuenta autenticada. |

Migración `20261112_0023`: tabla `accounts`, correo normalizado único, hash scrypt
con sal aleatoria, FK al perfil con borrado en cascada. No se almacenan contraseñas
en claro ni se incluyen hashes en exportaciones; el correo propio sí se exporta.
Registro con contraseñas de 8–24 caracteres; el login admite 8–128 para conservar
el acceso a cuentas anteriores. Errores de credenciales genéricos y límite
compartido PostgreSQL de 10 intentos/minuto/IP en producción. El cálculo scrypt
se ejecuta fuera del event loop, con hasta dos cálculos simultáneos por proceso.
Parámetros scrypt `N=32768, r=8, p=3`, según las opciones de
[OWASP](https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html).
No se crean datos demo ni se eliminan datos reales.

Flutter guarda tokens en el almacén seguro, nunca la contraseña. Cambiar de cuenta
detiene los pendientes del perfil anterior y limpia su estado visible en memoria;
no traslada textos ni consentimientos. Un login explícito permite nuevas operaciones
sin revivir las canceladas. La sesión anónima sigue disponible.

Railway existente respondió `ready` durante esta tarea. Para activar el acceso:
desplegar este backend, aplicar `alembic upgrade head`, actualizar
`EXPECTED_DB_REVISION=20261112_0023` y verificar `/api/v1/ready` antes de distribuir
el nuevo APK. No se despliega ni fusiona como parte de estos cambios.

Pendientes explícitos: recuperación de contraseña por correo, verificación de
titularidad del email y Google. No se presenta el correo como verificado ni se
promete sincronización de títulos/notas privados entre dispositivos.

El frontend arranca en modo API contra Railway. El temporizador no se pausa por
`inactive/hidden/paused`; la pausa sigue siendo una acción explícita. Android muestra
el foco confirmado mediante un servicio con aviso en curso, separado del permiso
de acceso a uso. La prueba de aviso a 10 segundos requiere foco activo y permiso de
notificaciones, respeta Android y no escribe métricas/intervenciones ficticias.
No se solicitan pruebas físicas nuevas ni se certifica el 90%.
