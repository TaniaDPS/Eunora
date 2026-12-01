# Eunora — 02.2: duración personalizada independiente

- Los tres presets son fijos: Clásico 25+5, Equilibrado 30+10 y Profundo 45+15.
- Al pulsar **Personalizar ›**, validar y guardar los minutos, aparece una cuarta fila **Personalizado**, debajo de Profundo, con el mismo estilo de selección (verde intenso si activa; verde claro si inactiva).
- Si se cambia a uno de los tres presets, la duración personalizada continúa disponible durante la vida de esta pantalla.
- Guardar otra duración personalizada actualiza esa cuarta opción (no crea filas ilimitadas).
- **Eunora te sugiere** es un dato separado, proporcionado por el repositorio; la personalización no lo sobrescribe.
- El temporizador 02.3 recibe los valores realmente seleccionados para enfoque y descanso.
- El cuadro de presets crece 28 unidades de lienzo cuando existe personalización; solo la sugerencia se desplaza 14 unidades para ajustarse a la zona indicada. La sección de tareas, los interruptores y los botones conservan sus posiciones originales.
- Los valores personalizados se mantienen mientras se permanezca en la vista 02.2; no hay persistencia en backend ni almacenamiento del dispositivo.

## Comprobación

```powershell
flutter analyze
flutter test test/features/focus/focus_custom_duration_option_test.dart
flutter test
flutter run -d emulator-5554
```

Prueba visual: entrar en Preparar enfoque > Personalizar > guardar 42 y 8. Verificar que aparezca `Personalizado: 42 min + 8 min de descanso`, que Equilibrado siga en `30 min + 10 min`, y que se pueda alternar entre las opciones.
