# Estado del refactoring local

## Corrección puntual posterior a la re-revisión

**Verificado:** la historia 07 pasó el validador XP. Antes del cambio los dos casos de prueba dieron cuatro fallos al comprobar identidad y readiness: ambas sondas eligieron el proxy ficticio y ambas intentaron seguir una redirección. Los dobles bloquearon el acceso a sockets. Después del cambio, `.browser-venv/Scripts/python scripts/test_smoke_probe.py` devolvió `Ran 2 tests ... OK`. Ruff y formato pasaron en ambos archivos.

El smoke real con PostgreSQL efímero terminó con código 0, confirmó identidad y readiness, navegó de Comenzar a Continuar en Edge y devolvió `+3: All tests passed!` en los casos live. Registro: `docs/proxy-smoke.log`. Esta corrección queda pendiente de cierre por el revisor. La última ejecución completa de backend y Flutter corresponde a la etapa anterior.

## Seguimiento de la revisión independiente

**Verificado:** historias 04–06 válidas y pruebas de seguimiento inicialmente rojas. Se corrigieron los dos textos esperados en los escenarios de apoyo contextual y se hizo visible el botón antes de pulsarlo en la prueba de tareas. Se mantuvieron las aserciones posteriores.

| Área | Cambio y comprobación |
| --- | --- |
| Enfoque y Analítica | Los dos archivos de foco completos, Analítica y la guarda live devolvieron `+117: All tests passed!`. Dos casos adicionales verificaron la composición de AppDependencies y que Tiempos pase los mismos proveedores a Bienestar. Se ejecutaron en demo, empty y api; `+2: All tests passed!` por modo. |
| PostgreSQL | El seed verifica el enlace de su sesión y el contenedor antes de escribir. Pytest coteja el ID completo contra Docker local, el puerto publicado en loopback, la imagen, el almacenamiento temporal y el nombre de la base antes de eliminar tablas. Las guardas rechazan overrides de conexión. Cuatro pruebas negativas sin conexión a PostgreSQL pasaron. |
| API y navegador | El servidor smoke reserva su propio socket y comunica el puerto al ejecutor. Edge y Flutter apuntan a esa instancia. Los tres casos live verifican la identidad que entregó el proceso antes de escribir. Se ejecutó Alembic y la API confirmó readiness; Edge recorrió Comenzar → Continuar y Flutter devolvió `+3: All tests passed!`. [Captura](smoke-welcome.png). |
| CI y documentación | El job de calidad ejecuta las pruebas de estructura y aislamiento. La configuración de CI pasó el análisis YAML local. Los enlaces del README, guías, mapa y procedencia resolvieron en disco. |
| Verificación completa | Código 0 sobre el código final. Ambas suites de guardas (estructura y aislamiento) ejecutaron cuatro casos cada una. Ruff OK, 228 archivos con formato correcto, mypy OK en 115 fuentes, inventario API coincidente. Backend: `2227 passed in 394.86s`. Dart: 318 archivos sin cambios, análisis OK. Flutter: `01:26 +670 ~3: All tests passed!`. Los tres casos live se ejecutaron aparte en la instancia efímera. Registro local: `docs/revision-final.log`; smoke: `docs/review-smoke-final.log`. |

Para reproducir desde `app/`, ejecuta `.\verificar.ps1`. Para el smoke sigue los pasos de compilación y entorno de navegador del [README](../README.md). Para comprobar la composición por separado, desde `frontend/` ejecuta el siguiente bloque:

```powershell
foreach ($mode in 'demo', 'empty', 'api') {
    flutter test --no-pub "--dart-define=EUNORA_DATA_MODE=$mode" test/features/analytics/analytics_injection_test.dart
    if ($LASTEXITCODE) { throw "Falló el modo $mode" }
}
```

**Pendiente de validación independiente:** estos cambios. GitHub Actions, Android nativo, rendimiento, despliegue y eficacia del modelo quedan sin probar. El smoke comprueba dos pantallas y la operación de la API local. La comparación inicial con los orígenes tiene los límites descritos en [PROCEDENCIA.md](PROCEDENCIA.md).

## Primer traspaso

**Primer traspaso (histórico), verificación global en rojo.** `verificar.ps1` terminó con código 1 por las tres pruebas Flutter de enfoque que se detallan abajo. La salida de cierre fue `01:25 +664 ~3 -3: Some tests failed.` El backend aprobó la suite completa. Este resultado dio origen a la [revisión independiente](reviews/independent-review.md).

Decisión D-10. **Verificado** en la copia de aplicación. Git informa `No commits yet on main`. El origen remoto configurado es TaniaDPS/Eunora. El detalle por archivo y por SHA está en [PROCEDENCIA.md](PROCEDENCIA.md).

## Cambios

- Siete implementaciones demo de Flutter quedaron junto al área a la que sirven, bajo `data/demo/`. Se actualizaron sus consumidores, exportaciones y pruebas. El modo API usa loopback por defecto. Las vistas conservan su composición.
- Backend mantiene rutas HTTP, servicios, persistencia y migraciones en sus directorios originales. El generador demo tiene módulo propio y valida entorno, host y nombre de base. La clave de la cuenta se inyecta al ejecutar. La suite de integración rechaza un host ajeno al loopback.
- Workflows en la raíz con directorios y artefactos ajustados a cada componente. El lanzador de frontend resuelve su proyecto hermano. El ejecutor local crea y cierra un PostgreSQL efímero con nombre, puerto y credenciales nuevos; el navegador se conecta por loopback.
- [Mapa de funciones](MAPA-DE-FUNCIONES.md), [arranque y verificación](../README.md) e historias en `tickets/`. Los documentos de operación históricos de los componentes siguen siendo antecedentes.

La entrada CLI del generador demo dejó de aceptar `DATABASE_URL`. El caso de integración correspondiente ahora entrega un valor inválido en esa variable y comprueba que se usan los parámetros locales y el correo solicitado. Los consumidores HTTP conservan el contrato anterior.

## Evidencia de ejecución

| Comprobación | Resultado observado |
| --- | --- |
| `verificar_xp.py historia` | Tres historias válidas. Estimaciones orientativas y velocidad sin medir. |
| `py -3 scripts/test_layout.py` | Antes de importar: dos fallos, un error. Tras importar: dos fallos por URL y ubicación demo. Después de los cambios: tres pruebas OK. |
| Ruff, mypy, inventario y análisis Flutter | `All checks passed!`, `227 files already formatted`, `Success: no issues found in 115 source files`, `API inventory matches OpenAPI.`, `No issues found!`. Formato Dart: 314 archivos sin cambios. |
| `flutter test --no-pub --reporter expanded` | Antes de mover los proveedores y después: 664 aprobadas, tres omitidas por configuración de pruebas en vivo, tres fallos. El valor local de configuración se editó mientras la primera ejecución terminaba. |
| `flutter build web --no-pub --no-web-resources-cdn` | `Built build/web`. |
| Edge + Playwright | Migración Alembic en PostgreSQL nuevo, API ready desde el navegador, bienvenida, Comenzar y Continuar en la segunda pantalla. [Captura](smoke-welcome.png). |
| Flutter con API local real | Los tres casos omitidos en la suite normal se ejecutaron explícitamente contra la API y datos demo aislados: `+3: All tests passed!`. Incluyen registro/acceso, persistencia y lectura de datos demo. |
| Backend completo | Primera ejecución ya en la copia adaptada: 2224 aprobadas, tres fallos en la carga demo. Se corrigió la longitud de la clave efímera para cumplir el contrato de 8–24 caracteres. Cierre: `2227 passed in 511.28s (0:08:31)`. |

### Fallos de Flutter reproducidos

- `test/core/context_support_p14_test.dart`: faltan el texto de duración sugerida y el mensaje para el caso sin sugerencia.
- `test/features/focus/focus_controls_test.dart`: el caso de mostrar más tareas busca la clave `focus_tasks_toggle` y no la encuentra.

Se conservaron las aserciones. **No probado:** batería Android en dispositivo, matriz nativa de CI, workflows en GitHub, rendimiento y eficacia del modelo. `adb devices` no mostró dispositivos conectados. La primera suite íntegra de backend se ejecutó después de adaptar el aislamiento; falta una medición previa de backend con código idéntico al origen. Alcance de la captura: dos pasos del onboarding.

Verificado: ambos YAML de CI se pudieron analizar (cuatro trabajos en total) y las rutas de los 60 enlaces locales del README y de la documentación nueva existen.
