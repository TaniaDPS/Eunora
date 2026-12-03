# Verificación de correo y recuperación de contraseña

Revisión Alembic `20261203_0026`, sucesora de `20261130_0025`. Añade
`accounts.email_verified_at` (nullable) y `account_verification_codes`, sin
modificar contraseñas, nombres, perfiles ni datos funcionales existentes.
Los códigos se protegen con HMAC-SHA256 y una clave independiente; no se
exportan ni se registran en logs. La tabla usa FK con borrado en cascada al
perfil, y conserva como máximo una solicitud por perfil y finalidad. Las
solicitudes vencidas no pueden utilizarse y se reemplazan al reenviar.

## Configuración (solo backend)

En `backend/.env` local, conservar todas las variables existentes y agregar:

```dotenv
EXPECTED_DB_REVISION=20261203_0026
EMAIL_AUTH_ENABLED=false
AUTH_DETAILED_ERRORS=false
GMAIL_SENDER_EMAIL=
GMAIL_CLIENT_ID=
GMAIL_CLIENT_SECRET=
GMAIL_REFRESH_TOKEN=
EMAIL_CODE_SECRET=
```

`GMAIL_SENDER_EMAIL` es la cuenta Gmail que concedió `gmail.send`.
`GMAIL_CLIENT_ID`, `GMAIL_CLIENT_SECRET` y `GMAIL_REFRESH_TOKEN` se obtienen
localmente de `token.json` (campos `client_id`, `client_secret`, `refresh_token`).
Generar `EMAIL_CODE_SECRET` una vez con `python -c "import secrets; print(secrets.token_hex(32))"`.
No compartir ni versionar estos valores. No sustituir `GOOGLE_CLIENT_ID`, que
pertenece al login Google de Flutter. La API de correo usa HTTPS y no añade
dependencias. La renovación se realiza con Google antes de cada envío.

Mantener `EMAIL_AUTH_ENABLED=false` durante la transición: el registro antiguo
sigue funcionando, los endpoints de emisión/confirmación responden 503 y la
consulta de estado indica `enabled: false`. Activar solo en un backend de
prueba cuando se quiera validar el nuevo flujo completo. Al activar, el registro
tradicional nuevo exige verificación previa (por lo que un APK anterior no podrá
crear cuentas). Las cuentas anteriores conservan el acceso con contraseña.

## Contrato (prefijo `/api/v1/auth`)

| Método y ruta | Autenticación | Entrada | Respuesta exitosa |
| --- | --- | --- | --- |
| GET `/email-verification/status` | Bearer | Ninguna | 200 `{enabled, verified, via_google}` |
| POST `/email-verification/request` | Bearer | `{email}` | 202 `{message}` |
| POST `/email-verification/confirm` | Bearer | `{email, code}` | 200 `{message}` |
| POST `/password-reset/request` | Pública | `{email}` | 202 `{message}` (genérico por defecto) |
| POST `/password-reset/verify` | Pública | `{email, code}` | 200 `{reset_token}` |
| POST `/password-reset/confirm` | Pública | `{email, reset_token, password}` | 200 `{message}` |

Para un registro nuevo, obtener primero un perfil/sesión anónima con el flujo
existente, solicitar el código, confirmarlo usando el mismo Bearer y correo y
llamar a `/register` con el payload habitual antes de que expire el código.
La verificación previa queda asociada a ese perfil y correo, y se consume al
registrar. En una cuenta tradicional existente, confirmar el código mientras
está autenticada actualiza `email_verified_at`. No exigirla al iniciar sesión
con cuentas antiguas. Las cuentas Google se identifican mediante su identidad
Google y no admiten recuperación de contraseña en Eunora.

El restablecimiento solo se permite en cuentas tradicionales previamente
verificadas; las cuentas antiguas sin acceso necesitan soporte separado, no
una recuperación insegura. Al confirmar, se conserva el perfil y se actualiza
su hash scrypt; se revocan sus sesiones y se requiere un login nuevo.

Los códigos tienen seis dígitos, caducan a los diez minutos de la emisión y
se bloquean tras cinco intentos fallidos. Un reenvío reemplaza el anterior;
hay 60 segundos de espera. El limitador PostgreSQL existente se aplica incluso
en desarrollo para estas rutas: 4 solicitudes/hora por correo, 12/hora por IP, por finalidad;
100/día global; confirmaciones 20/hora por correo y 40/hora por IP, por finalidad. Se mantiene
el límite general de autenticación cuando está habilitado.

Por defecto, la recuperación responde de forma genérica sin confirmar existencia de cuenta.
El envío se despacha después de responder, dentro del proceso API, sin una cola
persistente. Si falla o reinicia el proceso, el usuario deberá solicitar otro
código después del intervalo. Verificación de correo informa fallos de envío.
No se promete una entrega efectiva ni protección absoluta frente a diferencias
de tiempo de las consultas a la base de datos.

## Validación y despliegue

1. Respaldar la BD, actualizar `EXPECTED_DB_REVISION` y reconstruir los contenedores.
2. Comprobar `alembic current` y `/api/v1/ready`.
3. Ejecutar Ruff, mypy, inventario y pytest con `EMAIL_AUTH_ENABLED=false` (los
   tests específicos activan la opción temporalmente y simulan Gmail).
4. Probar en una base de datos local la configuración habilitada y el flujo real.
5. Integrar Flutter, comprobar Google, acceso tradicional y perfil anónimo.
6. Mantener Railway desactivado hasta probar APK, migración, credenciales y CI.

Google OAuth externo en modo de prueba puede expirar a los siete días con
`gmail.send`. Resolver renovación/autorización estable y cuotas antes de un
uso permanente. No compartir secretos ni activar esta función en Railway sin
la migración y el frontend compatibles.

La verificación del código de recuperación lo consume y genera una autorización aleatoria de un solo uso, válida 10 minutos, cuyo digest se conserva en la misma fila. Las cuotas horarias de verificación y recuperación son independientes; la cuota diaria global continúa compartida.

## Mensajes específicos de acceso (opción explícita)

`AUTH_DETAILED_ERRORS=true` habilita errores de cuenta inexistente, contraseña
incorrecta, acceso con Google y correo sin verificar. El login conserva HTTP 401;
la solicitud de recuperación devuelve HTTP 409 con `account_not_found`,
`account_uses_google` o `email_not_verified` cuando corresponda. En este modo
la recuperación espera la aceptación de Gmail y devuelve 503 si falla el envío
o 429 durante el intervalo de reenvío. La aceptación no garantiza la entrega
en la bandeja de entrada. Las cuotas existentes permanecen activas y el límite
general de autenticación se fuerza incluso en desarrollo.

Esta opción revela la existencia de cuentas y facilita su enumeración. Mantener
`false` en Railway por defecto; activar únicamente tras aceptar expresamente
el riesgo de privacidad. Con `false` se conserva el contrato genérico previo.
No se modifican tablas, pruebas de identidad ni la autorización de un solo uso.
