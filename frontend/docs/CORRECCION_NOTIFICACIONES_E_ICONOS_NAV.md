# Corrección de notificaciones y barra de navegación · PR #1

## Problemas encontrados

- La barra `EunoraBottomNav` del parche de responsividad apuntaba a `assets/images/inicio/` y `assets/images/enfoque/`, cuando las imágenes definitivas se encuentran en `assets/images/shared/`.
- Al configurar una cuarta duración (`Personalizado`), solamente se desplazaba el mensaje de recomendación (14 px). La fila de notificaciones, las tareas, el mensaje personal y el botón de inicio conservaban coordenadas fijas.

## Solución

- Se restauran las seis rutas correctas de íconos dentro de `assets/images/shared/`, ya incluidas en `pubspec.yaml` y versionadas en el repositorio. Se conservan las variantes activa/inactiva y las zonas táctiles flexibles.
- Cuando aparece `Personalizado`, las secciones inferiores se desplazan 28 px respecto a la versión sin personalización; el lienzo también crece 28 px para que exista scroll cuando el dispositivo no tenga altura suficiente.
- La fila «¿Desactivar notificaciones?» ahora es un único componente táctil con `Row` y `Expanded`, incluyendo campana, etiqueta y control. La pulsación conserva la preferencia local actual y no modifica las notificaciones de Android.
- El botón de inicio, el mensaje personal y las tareas se desplazan con la misma regla, para que no aparezcan superposiciones entre zonas táctiles.
- Se utiliza explícitamente `Inter` en los rótulos de la barra inferior, con el peso según el estado seleccionado.

## Límites

No es una implementación real del permiso No molestar de Android. La composición general de 02.2 sigue usando un lienzo basado en Figma y no equivale a una migración íntegra a layouts intrínsecos.

## Validación

```powershell
flutter pub get
flutter test test/features/focus/focus_notifications_nav_regression_test.dart
flutter analyze
flutter test
flutter run -d emulator-5554
```

Comprobar visualmente la barra en Inicio y Enfoque, agregar una duración personalizada 42+8, verificar que notificaciones y las secciones inferiores bajan juntas y que se puede activar/desactivar la preferencia; repetir en 320×640 y un teléfono alto.
