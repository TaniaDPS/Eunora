# Eunora

La app Flutter vive en `frontend/` y la API FastAPI en `backend/`. Las migraciones originales están en `backend/alembic/versions/`. Consulta [el mapa](docs/MAPA-DE-FUNCIONES.md), [las procedencias](docs/PROCEDENCIA.md) y [los resultados](docs/REFACTOR-STATUS.md).

## Preparar el entorno en Windows

Desde esta carpeta, con Python 3.12, uv, Flutter y Docker Desktop:

```powershell
uv venv --python 3.12 backend/.venv
Push-Location backend
uv pip install --python .venv/Scripts/python.exe -c constraints.txt -e '.[dev]'
Pop-Location
Push-Location frontend
flutter pub get
Pop-Location
docker pull postgres:16-alpine
```

## Ejecutar

En una terminal usa `py -3 scripts/local_backend.py serve`. Crea un PostgreSQL temporal con puerto de loopback asignado por Docker, aplica Alembic y sirve la API en el puerto 8000. Los datos duran lo que dura el proceso. Ctrl+C cierra ese contenedor.

En otra terminal ejecuta `.\backend\scripts\start_frontend.ps1`. Abre http://127.0.0.1:5173. El modo predeterminado es API. Para explorar datos ficticios independientes de PostgreSQL usa `flutter run -d chrome --dart-define=EUNORA_DATA_MODE=demo` desde frontend. En el emulador Android local la API del host se indica con `--dart-define=EUNORA_API_BASE_URL=http://10.0.2.2:8000/api/v1`.

## Verificar

Ejecuta `.\verificar.ps1` desde esta carpeta. Revisa estructura, lint, formato, tipos, inventario y pruebas de ambos componentes. Cada ejecución de backend crea una base de prueba nueva. Para repetir la prueba de navegador con Edge instalado:

```powershell
uv venv --python 3.12 .browser-venv
uv pip install --python .browser-venv/Scripts/python.exe playwright
Push-Location frontend
flutter build web --no-pub --no-web-resources-cdn
Pop-Location
.browser-venv/Scripts/python scripts/local_backend.py smoke
```

Los documentos por componente incluyen antecedentes de staging. Los comandos locales vigentes son los de esta página. La prueba de navegador comprueba la identidad de una API enlazada a un puerto dinámico. El navegador dirige a esa instancia las solicitudes al valor compilado de desarrollo. Las pruebas live usan directamente su URL e identidad temporal. El seed y pytest comprueban el identificador del contenedor Docker, el puerto, la imagen y el almacenamiento temporal antes de escribir.

La rama inicial es main. Tras el commit raíz autorizado, develop será la rama de integración de las historias.
