# Estándar de responsividad para Eunora

## Reglas para nuevas pantallas y mantenimiento

1. Usar `SafeArea`, `LayoutBuilder`, `Row`, `Column`, `Expanded` y `Flexible` en lugar de ubicaciones absolutas para textos, acciones, tarjetas y listas cuyo contenido puede cambiar.
2. El marco 360×800 de Figma es una referencia visual, no una resolución fija de Android. Evitar `FittedBox(BoxFit.fill)` que deforme un marco con diferente relación de aspecto.
3. En textos largos, no superponer acciones. Reservar el espacio del botón y permitir saltos de línea o `TextOverflow.ellipsis` con un mecanismo accesible para leer el texto completo.
4. Mantener la barra inferior fija y con objetivos táctiles accesibles; nunca colocar iconos o etiquetas que intercepten la pulsación de otro widget.
5. Las listas de tamaño variable deben ser desplazables o crecer naturalmente. Los paneles de texto no deben depender de una altura fija sin gestión explícita del overflow.
6. La escala de texto configurada en Android es parte del contrato visual. Probar con 1.0, 1.3 y 1.6, además de pantallas angostas y altas.
7. Evitar usar identificadores textuales para localizar widgets en tests de navegación; utilizar `ValueKey`/semántica estable.
8. Las interacciones asíncronas deben comprobar `mounted` antes de reconstruir o navegar. El estado de tareas debe tener una única fuente de verdad por actividad.
9. Probar visualmente mínimo 320×640, 360×800 y 412×915, teclado visible, modo horizontal y un nombre de objetivo/tarea largo.

## Aplicación actual

Las páginas 02.1–02.5 usan provisionalmente `FocusCanvasViewport` para impedir distorsión vertical y habilitar scroll solo cuando hace falta. La navegación inferior y las filas de actividad/tarea ya son widgets con restricciones flexibles. La conversión **total** de los Stack posicionados restantes a diseños intrínsecos todavía no está finalizada; no considerar Eunora completamente responsiva hasta validar pantallas restantes, accesibilidad y escalas grandes en Android.
