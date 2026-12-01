# P-02: entrada anónima y recuperación de sesión

Esta entrega adapta la integración del PR #7 a la estructura de `main` posterior
al PR #8 (`98451fc`). Conserva `app/`, las features reorganizadas, los repositorios
compartidos y el permiso INTERNET ya incorporado allí. No modifica el contrato
de FastAPI ni agrega cuentas tradicionales.

## Ejecutar el modo API

```powershell
flutter run --dart-define=EUNORA_DATA_MODE=api --dart-define=EUNORA_API_BASE_URL=http://10.0.2.2:8000/api/v1
```

`10.0.2.2` corresponde al emulador Android; para web o un teléfono usa la URL
alcanzable de tu backend. Web requiere CORS. El host/puerto elegido forma parte
del espacio local de la credencial; usa el mismo servidor para recuperarla.
La configuración distribuible HTTPS y firma final corresponden a P-19.

El modo `demo` sigue disponible para revisar diseño. Sus formularios de cuenta
no forman parte del recorrido API ni se presentan como autenticación real.

## Comportamiento implementado

- Al abrir, la app comprueba la credencial existente antes de presentar el producto.
  Se muestra carga o un error recuperable; fallar no redirige silenciosamente al alta.
- Una instalación nueva no envía solicitudes de creación antes de confirmar el
  aviso. El recorrido API llega directamente al perfil anónimo, sin correo/Google.
- La credencial se genera y guarda de forma segura **antes** del primer POST.
  Un alta cuya respuesta se perdió puede recuperarse también después de cerrar
  y volver a abrir la app, usando el mismo token y la versión del aviso guardada.
- Red, timeout, almacenamiento ilegible o 401 no autorizan sustituir la credencial.
  Los errores no imprimen tokens. Reintentar mantiene el mismo perfil.
- Un 401 durante uso del producto invalida la caché y retira las rutas de producto;
  la pantalla de recuperación conserva la credencial y ofrece reintento explícito.
- Cuenta y acceso en API muestra sesión anónima, sus límites y operaciones reales
  de renovar credencial/cerrar sesión. No afirma respaldo entre dispositivos.

## Rotación y revocación

`AnonymousSessions` serializa sus operaciones y guarda un pequeño journal dentro
del mismo almacenamiento seguro. Ni el token actual ni el candidato se guardan en
SharedPreferences. Las páginas nunca reciben sus valores.

Al rotar, guarda `pending_rotation` antes de enviar el candidato al backend. Si
se pierde respuesta, primero comprueba si el candidato ya autentica al mismo
perfil; si aún no autentica, intenta rotar con el token anterior y el mismo
candidato. Nunca genera otro candidato para ocultar un resultado incierto.
Un fallo de escritura posterior al commit del servidor deja el journal recuperable.

Cerrar sesión muestra una confirmación que distingue revocación de borrado.
`revocation_pending` se guarda antes de DELETE. Si la respuesta se pierde, la
recuperación confirma la revocación; un 401 de esa misma credencial significa
que ya no permite acceso. El marcador cerrado impide restaurar/recrear el perfil.
No se llama a DELETE de perfil como efecto de cerrar sesión.

Solo desde la pantalla de sesión no disponible, tras otra confirmación explícita,
la persona puede descartar esa credencial y volver al onboarding de un perfil
nuevo. Ese paso no crea automáticamente el perfil ni borra los datos del servidor.
Los textos privados de los adaptadores siguen separados por API/perfil y no se
transfieren al nuevo perfil. El borrado integral de datos locales/remotos es P-17.

## Arquitectura de integración

El recorrido activo de esta entrega es `AppDependencies.forApi` → repositorios
adaptados → `core/api/ApiClient`/`ApiTransport`/`AnonymousSessions` → FastAPI.
`SecureCredentialStore` conserva el journal de sesión por URL. `core/network` y
`core/storage/SessionStorage` del refactor anterior siguen como infraestructura
preparada; no son un segundo origen de identidad del recorrido API. No escribir
un token en ese scaffold para intentar cambiar la sesión del producto.

Las decisiones de producto todavía pendientes no se resuelven cambiando el modo
de sesión: frecuencia elegida/consentimiento de métricas (P-03), foco remoto,
UsageStats, pausas, analítica, avisos nativos, cola durable general y borrado total
siguen en sus entregas. La protección de replanificación demo del adaptador anterior
se conserva al portarla a las páginas reorganizadas.

## Verificación

```powershell
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build web --release --dart-define=EUNORA_DATA_MODE=api --dart-define=EUNORA_API_BASE_URL=http://127.0.0.1:8000/api/v1
```

Las pruebas de `session_recovery_test.dart` simulan el servidor y el almacenamiento:
tres reinicios con un corte de red, alta/rotación con respuesta perdida, escritura
fallida tras rotación, impedimento de rotar sin guardar primero, revocación incierta,
credenciales ilegibles y 401 sin crear perfil nuevo.
`anonymous_session_flow_test.dart` verifica recuperación/reintento, 401 al abrir y
durante el uso, confirmación antes de descartar credencial/cerrar, recorrido completo
de onboarding sin POST previo al aviso y ausencia de login simulado en la vista API.
El recorrido detectó un desborde en introducción; las tarjetas ahora usan una altura
mínima y pueden crecer con su texto.

Validación local de esta entrega: formato de 239 archivos sin cambios pendientes,
análisis sin problemas y **269 pruebas aprobadas**, con una prueba live omitida
explícitamente por no disponer aquí de backend de desarrollo. Las 16 pruebas
locales de ciclo de sesión del repositorio backend también pasaron. Los resultados
del CI del commit publicado se registran en su PR, sin atribuir estos mocks a PG.

La prueba live heredada (`EUNORA_LIVE_API=true`) requiere un backend de desarrollo
y crea/elimina su propio perfil. Su omisión predeterminada no se presenta como una
ejecución contra PostgreSQL. Los mocks y una compilación no certifican un teléfono:
la validación del almacenamiento nativo, reinicio real y cortes de red Android se
registra en P-19/P-20. C01 no se marca certificado por esta entrega técnica.
