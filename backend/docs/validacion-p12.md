# P-12 — Evidencia y límites de validación

Fecha: 10 de noviembre de 2026. Estado: implementación preparada para revisión;
CI completo del SHA final pendiente. PRs a `main`, sin merge automático.

## Base remota comprobada

- Backend `1a7829720d06f0db537254df51e07fecd16992af`, P-11 fusionado en #45.
  Checks `backend-quality` y `backend-tests-postgres` aprobados:
  [ejecución de base](https://github.com/sebastiancortes98/bienestar-digital-backend/actions/runs/42842232215).
- Frontend `9278acf3ab2a18bc4bc7dfd2183c7859dc625304`, #18 confirmado fusionado.
  Analyze/Test/Build y Android API 24/36 aprobados. Android API 33 falló en ese SHA,
  antes de P-12: [ejecución de base](https://github.com/FacundoLazo71/eunora-frontend/actions/runs/42842264370).
  No se reejecutó ni se atribuye ese resultado a P-12.

## Backend local

Python 3.12 del contenedor de desarrollo y PostgreSQL 16 Alpine en contenedor
exclusivo `eunora-p12-postgres`, base `bienestar_test`, sin volumen de la app.

- `pytest tests/test_wellbeing.py tests/integration/test_wellbeing.py -q`:
  **31 passed**. Valida coerciones y texto rechazados, rango, consentimientos
  independientes/versionados, revocación, replay concurrente, aislamiento,
  exportación paginada, cascada de perfil, retención y upgrade/downgrade.
- Tras ajustar las expectativas de head heredadas: `test_legacy_category_migration.py`
  más cuatro regresiones PostgreSQL de instalación/actualización de objetivos,
  intención y hábitos: **90 passed**.
- Ruff check/format aprobados; Mypy aprobado en 97 archivos; inventario regenerado:
  **83 operaciones**, 80 protegidas. Los comandos estáticos no migran la base.

La suite completa iniciada antes de acordar validación proporcional se interrumpió
al detectar cuatro expectativas del head anterior: 175 passed, cuatro fallos de
expectativa `0018` frente a `0019`. Se corrigieron y pasaron los casos afectados;
no se repitió toda la suite local. El CI final ejecutará calidad, migraciones,
pruebas unitarias, PostgreSQL y cobertura una vez por PR.

## Flutter local

Flutter 3.47.8 / Dart 3.13.7, tag oficial `737ba8f885`, sin actualizar dependencias.

- Persistencia P-12 y regresiones de navegación/carga/analítica de bienestar:
  **32 passed**. Incluye reinicio sin red, notas fuera del payload, respuesta perdida,
  consentimiento revocado o sustituido por otra concesión, estados HTTP de fallo,
  borrado recuperable, exportación optativa y combinación de 102 registros paginados.
- La suite general iniciada previamente terminó con 455 passed, una omitida y tres
  fallos de navegación/carga del store en memoria. La corrección conserva la carga
  persistente en producción y evita encadenar el store efímero entre pruebas; las
  regresiones afectadas están incluidas en las 32 pruebas aprobadas anteriores.
- La pantalla nueva de historial tiene dos casos aprobados: ancho 320 px y borrado
  de fechas anteriores, más exportación con/sin notas. El segundo se verificó tras
  corregir un indicador de carga que seguía activo durante el diálogo. Análisis
  final de los archivos modificados aprobado; no se repitieron casos ya aprobados
  que no fueron afectados por esa corrección.

No se generó APK local ni se hicieron pruebas físicas. La instalación local encontró
la restricción Windows de symlinks al preparar plugins; análisis/tests se ejecutaron
con dependencias resueltas y `--no-pub`, sin modificar Gradle ni reutilizar APKs.
La compilación Android y los emuladores corresponden al CI estándar del PR final.

## Límites

El [contrato](wellbeing-contract.md) define retención remota de 90 días y limpieza
diaria con Compose. Otros despliegues deben configurar su ejecución. No se afirma
que el servicio ya esté desplegado. P-17 conserva exportación/borrado global local,
respaldos y ciclo de datos del resto de módulos. P-13 conserva analítica integral.
No se certifica el 80 % ni el 90 % de la release por estos resultados técnicos.

No se espera ni se consulta periódicamente el workflow final. El resultado queda
pendiente hasta una revisión posterior solicitada por el usuario.
