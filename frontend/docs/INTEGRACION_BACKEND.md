# Preparación para integración Flutter–FastAPI

## Objetivo

Estado posterior a P-02: existe integración API anónima y repositorios portados a
la estructura actual. El recorrido activo y la recuperación de credencial están en
[SESION_ANONIMA_P02.md](SESION_ANONIMA_P02.md). `core/network`/`SessionStorage` que
se describen abajo son el scaffold anterior del refactor, no el almacenamiento de
la sesión que usa `AppDependencies.forApi`; no deben mezclarse ambas credenciales.
Las secciones de integración futura siguientes conservan ese contexto de preparación.

El frontend mantiene separadas la interfaz, los contratos de dominio y las fuentes de datos. 
La futura integración con FastAPI no debe introducir solicitudes HTTP directamente en páginas o widgets.

## Flujo de dependencias

```text
Página o widget
    ↓
Contrato de repositorio
    ↓
AppDependencies
    ↓
Demo / Empty / Remote
    ↓
ApiClient
    ↓
FastAPI 
```

Reglas de integración
1. Las páginas dependen de contratos, no de ApiClient.
2. Los contratos se mantienen en domain/.
3. Las implementaciones remotas se crean en data/.
4. Los DTOs de la API se mantienen separados de los modelos de interfaz.
5. ApiClient centraliza URL, timeout, JSON y errores.
6. AuthInterceptor agrega el token Bearer.
7. SessionStorage conserva el token mediante almacenamiento seguro.
8. AppDependencies selecciona el modo demo, empty o api.
9. Los contratos definitivos se validan con el responsable del backend antes de implementarlos.
10. Los datos personales y tokens no deben aparecer en logs.
 
Estructura esperada por feature
feature/
├── data/
│   ├── demo_feature_repository.dart
│   ├── empty_feature_repository.dart
│   ├── remote_feature_repository.dart
│   └── feature_dto.dart
├── domain/
│   ├── feature_model.dart
│   └── feature_repository.dart
├── pages/
├── widgets/
└── feature.dart

No todas las features necesitan las tres implementaciones. Solo deben crearse cuando exista un contrato real que las justifique.
Configuración
La URL se entrega mediante:
EUNORA_API_BASE_URL

Android Emulator utiliza:
http://10.0.2.2:8000/api/v1

Un dispositivo físico utiliza la IP local del computador durante desarrollo. Producción debe utilizar HTTPS.
Sesión
La sesión anónima utilizará:
Authorization: Bearer <session_token>

El token debe almacenarse con SecureSessionStorage. La creación, recuperación, rotación y revocación se implementarán cuando el contrato definitivo sea validado con backend.
Validación requerida
Antes de integrar una feature:
1. Confirmar endpoint y método HTTP.
2. Confirmar campos obligatorios y opcionales.
3. Confirmar códigos de respuesta.
4. Confirmar formato de errores.
5. Crear DTOs y mapeadores.
6. Crear pruebas con MockClient.
7. Implementar el repositorio remoto.
8. Registrar la implementación en el modo api.
9. Ejecutar análisis, tests y compilación Android.
