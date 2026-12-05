# Acceso por correo y estabilización de foco

Extensión solicitada el 12 de noviembre de 2026, previa a la entrega P-19/P-20.
Actualización 1 de diciembre de 2026: incluye acceso con Google; Firebase queda fuera.

| Endpoint | Comportamiento |
| --- | --- |
| POST `/api/v1/auth/register` | Requiere sesión actual y vincula correo/contraseña a ese perfil, conservando datos y consentimientos. Repetir el mismo registro es recuperable. |
| POST `/api/v1/auth/login` | Verifica credenciales y devuelve sesión del mismo perfil. `client_session_token` se conserva antes del HTTP para recuperar una respuesta perdida sin duplicar sesiones. |
| POST `/api/v1/auth/google` | Bearer opcional: sin sesión crea o recupera una cuenta Google; con Bearer vincula el perfil anónimo. El apodo local se envía solo al vincular. |
| PUT `/api/v1/profiles/me/display-name` | Requiere sesión y cuenta registrada; un perfil anónimo recibe 403. |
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
`EXPECTED_DB_REVISION=20261203_0026` y verificar `/api/v1/ready` antes de distribuir
el nuevo APK. No se despliega ni fusiona como parte de estos cambios.

La revisión 0026 incorpora recuperación y verificación de correo mediante Gmail API,
desactivadas por defecto hasta integrar Flutter. No se promete sincronización
de títulos/notas privados entre dispositivos. Ver [activación y contrato](email-verification.md).

El frontend arranca en modo API contra Railway. El temporizador no se pausa por
`inactive/hidden/paused`; la pausa sigue siendo una acción explícita. Android muestra
el foco confirmado mediante un servicio con aviso en curso, separado del permiso
de acceso a uso. La prueba de aviso a 10 segundos requiere foco activo y permiso de
notificaciones, respeta Android y no escribe métricas/intervenciones ficticias.
No se solicitan pruebas físicas nuevas ni se certifica el 90%.

## Nombre visible y privacidad

El apodo anónimo no se envía al servidor. En el registro por correo se guarda
el nombre elegido; al vincular un perfil con Google se conserva el apodo que el
usuario proporciona en ese momento, o el nombre del token verificado. En un
alta Google sin Bearer se usa solo el nombre del token. Un nuevo inicio de
sesión nunca reemplaza un nombre personalizado. El nombre registrado puede
editarse, exportarse y eliminarse junto con el perfil. No se utiliza para
detección ni entrenamiento. Los títulos y notas privados permanecen locales.

Para desplegar las revisiones 0024 y 0025, seguir la sección de actualización
de autenticación en [P-18 Railway](p18-railway-staging.md).

Los errores genéricos siguen siendo el valor predeterminado. La opción `AUTH_DETAILED_ERRORS=true` permite mensajes específicos de acceso y recuperación solo en desarrollo o pruebas controladas, con riesgo de enumeración de cuentas. En producción se exige `false`; ver [configuración y privacidad](email-verification.md).
