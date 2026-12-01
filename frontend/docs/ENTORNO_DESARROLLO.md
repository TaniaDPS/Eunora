# Entorno de desarrollo de Eunora (Android / Flutter)

Fecha de primera documentación: **26 de octubre de 2026**.

Este documento distingue datos **observados** en los comandos/capturas compartidos de datos **por confirmar**. No se debe inventar una versión a partir de otra ni confundir Android Studio con Visual Studio.

## Componentes observados

| Componente | Versión o configuración | Evidencia / alcance |
|---|---|---|
| Sistema operativo | Windows 10 Pro, 64 bits, 22H2 (compilación 19045.6466) | `flutter doctor` compartido |
| Flutter SDK | **3.47.8**, canal **stable** | `flutter doctor` compartido |
| Ruta Flutter | `C:\src\flutter\flutter` | `flutter doctor` compartido |
| Dart SDK | **Integrado en Flutter** | El Dart independiente de WinGet se desinstaló para resolver conflicto de `PATH` |
| Ruta Dart esperada | `C:\src\flutter\flutter\bin\cache\dart-sdk` | Ruta del SDK embebido en Flutter; versión exacta por confirmar |
| Android SDK local | `C:\Users\Facu\AppData\Local\Android\Sdk` | Mensajes de compilación Gradle |
| Android SDK herramientas | `36.0.0` en la primera ejecución de `flutter doctor` | No confundir con versión del SO del emulador |
| Android SDK Platform | **API 36**, revisión 2, instalada | Log de instalación de compilación |
| NDK requerido | **28.2.13676358** | Versión requerida por Gradle; compilación posterior se completó |
| Gradle descargado | **9.3.1** | Ruta `.gradle/wrapper/dists/gradle-9.3.1-all/` en logs |
| Emulador AVD | **Pixel 7**, arquitectura x86_64, perfil 1080 × 2400 | Captura de creación del AVD |
| Imagen seleccionada al crear AVD | **Android 17 (API 37)** con Google Play | Captura de Android Studio, **verificar versión ejecutada realmente** |
| ID del emulador | `emulator-5554` en esa sesión | `flutter devices` y `flutter run` |
| Proyecto Flutter | `C:\Users\Facu\eunora` | Rutas de compilación y pruebas |
| SDK de Windows / C++ | Advertencia de Visual Studio para compilar Windows | **No** impide desarrollo para Android |
| Tipo de aplicación | Flutter para Android; `debug` en emulador | `flutter run -d emulator-5554` |

## Pendientes de confirmar

- **Versión de Android Studio**: **no consta** en las capturas. La versión **Visual Studio Community 2026 18.7.3 no es Android Studio**.
- Versión exacta del Dart embebido (`dart --version`).
- Versión JDK realmente utilizada por Gradle (`java -version`, `flutter doctor -v`).
- Versión exacta del SO **que está corriendo** el emulador, no solo la imagen elegida originalmente.
- Versiones de plugins Flutter y Dart dentro de Android Studio / VS Code.
- Versión de VS Code y ubicación efectiva de `JAVA_HOME` si existe.

## Comandos de actualización del inventario

Ejecutar en **PowerShell** dentro de `C:\Users\Facu\eunora`:

```powershell
flutter --version
dart --version
flutter doctor -v
flutter emulators
flutter devices
& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" -s emulator-5554 shell getprop ro.build.version.release
& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" -s emulator-5554 shell getprop ro.build.version.sdk
java -version
```

En Android Studio: **Help → About** para ver la versión real; **Tools → SDK Manager → SDK Tools / SDK Platforms** para SDK y NDK; **Device Manager** para imagen del AVD.

Para verificar el entorno de desarrollo, se pueden ejecutar los comandos `flutter doctor -v`, `flutter --version` y `dart --version`. Estos permiten consultar las herramientas instaladas y comprobar su configuración sin utilizar scripts adicionales.

## Reglas de actualización

1. Modificar este archivo cuando cambie el SDK, AVD, IDE, Gradle, NDK o plataforma objetivo.
2. Registrar la versión real **observada**; no inferirla de otra herramienta.
3. Mantener los comandos reproducibles y evitar dependencias de rutas personales cuando sea posible.
4. Los datos demo no son una base de datos local; el backend previsto es FastAPI/PostgreSQL.
