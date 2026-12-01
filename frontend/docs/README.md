# Documentación de Eunora (Flutter)

Esta carpeta centraliza cambios, decisiones, navegación y pendientes de la aplicación móvil. No es la documentación del backend FastAPI.

- **CHANGELOG.md**: cambios por entrega.
- **ARQUITECTURA.md**: dependencias, modelos, repositorios y estructura general.
- **NAVEGACION.md**: mapa de destinos, controles y recorridos entre pantallas.
- **PENDIENTES.md**: decisiones de integración y funcionalidades faltantes.
- [Foco API y recuperación P-05](FOCO_API_P05.md).
- [Objetivos, tareas y hábitos P-06](OBJETIVOS_HABITOS_P06.md).

**Fuente visual:** archivo Figma Eunora (cuenta institucional), páginas `01 · Design System` y `02 · App Screens`.
La incorporación de nuevas pantallas no debe duplicar imágenes compartidas, datos demo en widgets ni lógica de autorización del backend.

## Regla de mantenimiento

Cada nueva pantalla agrega una entrada al changelog con frame/node de Figma, rutas modificadas, pruebas y pendientes. Los datos se consumen por contratos de repositorio: UI → modelos/contratos → adaptadores demo o API.
