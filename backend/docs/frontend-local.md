# Flutter y FastAPI en el monorepo

La nota histórica describía dos clones y un SDK descargado en una ruta de equipo. La [guía de arranque vigente](../../README.md) usa las carpetas hermanas frontend y backend, PostgreSQL efímero y el lanzador local.

El backend ofrece [registro y acceso por correo](../app/api/routes/accounts.py) además de sesiones anónimas. Los [casos live](../../frontend/test/integration/api_live_test.dart) verifican el acceso y la persistencia con datos sintéticos.
