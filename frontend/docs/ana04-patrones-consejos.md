# ANA04 — Patrones y consejos

- Resumen: patrón de enfoque semanal con al menos cuatro días distintos y un máximo único (regla existente).
- Bienestar: consulta los últimos 31 días de analítica remota y los registros de ánimo/energía disponibles del perfil. El patrón de enfoque usa segundos efectivos por hora local, no una hora de inicio inferida. Tarjeta y detalle comparten la misma regla: cuatro días distintos, máximo único, sin días con sesiones de duración desconocida. Los datos demo mantienen su fuente separada.
- Otros patrones: mantienen los mínimos existentes (dos días por grupo para las comparaciones de energía, ánimo/objetivos y meditación; seis días con pares de uso social y ánimo y al menos dos por grupo para uso social). No se separan días con el mismo uso social en grupos de menor y mayor uso. No se inventan observaciones ausentes ni se interpretan asociaciones como causas. Algunas métricas (pantallas tardías, meditación por día y días confirmados sin objetivos completados) todavía no se entregan como observaciones fiables a Bienestar; esos patrones permanecen ausentes en modo API cuando no hay evidencia.
- Consejos: seis ideas generales de uso de Eunora, sin afirmaciones de eficacia clínica ni personalización, disponibles incluso sin historial. No cambian el motor de intervenciones, IA ni preferencias. No se añaden estudios inventados.

## Validación local pendiente

```powershell
flutter analyze
flutter test test/core/analytics_p13_test.dart test/features/analytics/analytics_focus_pattern_page_test.dart test/features/analytics/analytics_advice_page_test.dart test/features/analytics/analytics_progress_page_test.dart
flutter test
```

En emulador: abrir Bienestar con una cuenta sin registros, comprobar el estado vacío; probar una cuenta de prueba aislada con cuatro días de enfoque confirmado, verificar la hora y detalle con los datos; comprobar que un empate o menos de cuatro días no genere patrón. Abrir Progreso > Más consejos en una cuenta nueva y comprobar categorías y detalles. No introducir registros simulados en una cuenta real.
