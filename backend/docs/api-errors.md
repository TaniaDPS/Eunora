# API Errors

La API utiliza una estructura de respuesta común para manejar errores de forma consistente y evitar exponer información interna o sensible al cliente.

## Formato general

Las respuestas de error utilizan la siguiente estructura:

```json
{
  "error": {
    "code": "error_code",
    "message": "Error message"
  }
}
```

El campo `code` identifica el tipo de error y `message` entrega una descripción segura para el cliente.

## 401 - Unauthorized

Cuando una solicitud no posee una sesión válida, la API responde con:

```json
{
  "error": {
    "code": "unauthorized",
    "message": "A valid anonymous session is required"
  }
}
```

La respuesta incluye el encabezado:

```text
WWW-Authenticate: Bearer
```

No se entregan detalles que permitan distinguir entre credenciales ausentes, inválidas o revocadas.

## 404 - Route Not Found

Cuando la ruta solicitada no existe, la API responde con el código:

```text
route_not_found
```

## 405 - Method Not Allowed

Cuando se utiliza un método HTTP no permitido para una ruta, la API responde con el código:

```text
method_not_allowed
```

La respuesta conserva los encabezados HTTP originales, incluyendo `Allow`.

## 409 - Conflict

Los errores de integridad de datos responden con estado HTTP `409`.

La respuesta es genérica y no expone detalles internos de PostgreSQL, SQLAlchemy o de la base de datos.

## 422 - Validation Error

Los errores de validación responden con estado HTTP `422`.

La API entrega únicamente información segura de cada error:

- `location`: ubicación del error.
- `message`: descripción del error.
- `type`: tipo de error.

Los valores enviados por el usuario no se incluyen en la respuesta.

## 500 - Internal Server Error

Los errores inesperados responden con:

```json
{
  "error": {
    "code": "internal_server_error",
    "message": "An unexpected internal error occurred"
  }
}
```

Los detalles técnicos y el traceback se registran internamente y no son enviados al cliente.

## 503 - Database Not Ready

El endpoint `/ready` comprueba la disponibilidad de PostgreSQL y la revisión esperada de la base de datos.

Si la base de datos no está disponible, responde con:

```text
database_not_ready
```

Si la revisión de la base de datos no corresponde a la esperada, responde con:

```text
database_revision_mismatch
```

Ambos casos utilizan estado HTTP `503`.

## X-Request-ID

Todas las respuestas incluyen el encabezado `X-Request-ID`.

Un identificador proporcionado por el cliente se conserva únicamente si:

- Tiene entre 1 y 64 caracteres.
- Utiliza caracteres `A-Z`, `a-z`, `0-9`, `.`, `_` o `-`.

Si está ausente o no es válido, la API genera un nuevo identificador.

El mismo `X-Request-ID` se utiliza en los logs para facilitar el seguimiento de las solicitudes sin registrar información sensible.