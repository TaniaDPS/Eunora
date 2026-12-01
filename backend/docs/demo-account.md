# Cuenta demo local

Con PostgreSQL aislado y migrado, el módulo `scripts.demo.seed_demo_account` carga datos ficticios. La clave se entrega mediante `DEMO_ACCOUNT_PASSWORD`. La prueba de integración comprueba dos cargas consecutivas y la conservación de datos ajenos. El ejecutor local crea una clave temporal para cada suite.

La aplicación habitual inicia en modo API sin cargar esta cuenta.
