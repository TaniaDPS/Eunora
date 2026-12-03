# Flutter y FastAPI en el monorepo

La nota histórica describía dos clones y un SDK descargado en una ruta de equipo. La [guía de arranque vigente](../../README.md) usa las carpetas hermanas frontend y backend, PostgreSQL efímero y el lanzador local.

El backend ofrece [registro y acceso por correo](../app/api/routes/accounts.py) además de sesiones anónimas. Los [casos live](../../frontend/test/integration/api_live_test.dart) verifican el acceso y la persistencia con datos sintéticos.

## Autenticación de Google y nombre de usuario

El apodo anónimo permanece únicamente en el dispositivo. Solo al registrar o vincular una cuenta puede enviarse el nombre elegido; el cambio de nombre remoto exige una cuenta registrada (correo o Google). Para probar Google, configura `GOOGLE_CLIENT_ID` con el ID OAuth Web del frontend y usa el backend con migración `20261203_0026`. Ver [contrato de cuentas](auth-email.md).
