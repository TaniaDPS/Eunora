# P-02 — Entrada anónima y sesión persistente

Estado: **confirmada por el solicitante el 7 de noviembre de 2026**, tras la
fusión de [frontend #9](https://github.com/FacundoLazo71/eunora-frontend/pull/9)
y [backend #36](https://github.com/sebastiancortes98/bienestar-digital-backend/pull/36).
Merge frontend: `9bbe34b`; merge backend: `18c31c4`.
Entrega de frontend: [PR #9](https://github.com/FacundoLazo71/eunora-frontend/pull/9),
commit `80177e703acf85c9fb1ea8863e2776ec13e668ff`.

P-01 fue confirmada después de la fusión del PR #35 en `main` (`260b4bb`).
Esta entrega no modifica contratos, esquemas ni comportamiento del backend:
utiliza alta/consulta/rotación/revocación de sesión existentes.

## Implementación

- Se integra el trabajo previo del PR #7 de Flutter con el main reorganizado por
  el PR #8 (`98451fc`), conservando las features y dependencias compartidas nuevas.
  El permiso INTERNET ya está presente en ese main; no se atribuye su alta a P-02.
- En modo API, arranque con carga, recuperación y reintento. Una credencial
  rechazada o una caída de red no redirigen silenciosamente a crear otro perfil.
- Un alta iniciada tras aceptar el aviso persiste el token antes de POST y se
  recupera con el mismo token, incluso al reiniciar después de perder la respuesta.
- El onboarding API va directamente al perfil anónimo. Cuenta y acceso muestra
  las operaciones reales de sesión y sus límites; no ofrece correo/Google ni
  promete recuperación entre dispositivos. Demo sigue como herramienta de diseño.
- Rotación: se guarda primero el candidato; ante una respuesta perdida se comprueba
  si ya autentica al mismo perfil, o se reintenta con el mismo candidato y token anterior.
- Revocación: confirmación explícita y journal previo a DELETE. Una respuesta
  perdida no permite restaurar o recrear el perfil cerrado. Revocar no borra datos.
- Un 401 durante uso retira las rutas de producto y conserva la credencial.
  Descartarla para comenzar otro perfil exige una confirmación adicional y regresar
  al onboarding; ese paso por sí solo no envía una nueva creación ni borra el perfil anterior.

El journal se guarda en almacenamiento seguro por URL de API, sin tokens en
SharedPreferences o logs. Los textos privados de los adaptadores mantienen su
separación local por servidor/perfil. El borrado integral sigue siendo P-17.

La adaptación de ramas conserva los repositorios API existentes. Fue necesario
esperar las escrituras asíncronas en la nueva página de agenda y mantener fuera
de API su replanificación demo; no se implementa P-07 por ello. El recorrido de
onboarding detectó un overflow en introducción; las tarjetas pueden crecer con el texto.

## Validación

| Comprobación local | Resultado |
| --- | --- |
| Formato Flutter | 239 archivos sin cambios pendientes |
| `flutter analyze` | Sin problemas |
| Suite completa Flutter | **269 aprobadas**, una prueba live omitida por requerir backend de desarrollo |
| Pruebas backend de ciclo de sesión | **16 aprobadas**, 3,34 s; no son pruebas nuevas de PostgreSQL |
| Nuevos escenarios de protocolo | Tres reinicios/corte de red; alta/rotación/revocación con respuesta perdida; fallo de escritura; credencial ilegible; 401 sin sustitución |
| Nuevos recorridos UI | Arranque/reintento, 401 durante uso, confirmaciones, onboarding hasta alta sin POST previo al aviso y vista de sesión API sin login demo |

El resultado de CI del commit publicado y su compilación se registran en el
PR del frontend. Este PR documental no transforma una prueba con mocks en una
validación nativa. No se ejecutó aquí la prueba live contra PostgreSQL ni un APK
en teléfono físico.

## Alcance pendiente

**C01 sigue sin certificación integral**: P-03 debe completar preferencias y los
consentimientos de procesamiento/entrenamiento, y P-19/P-20 comprobarán almacenamiento
nativo, reinicio, cortes de red y APK configurado en un dispositivo real.
P-02 no concede automáticamente consentimiento para métricas ni habilita UsageStats,
foco remoto, avisos o ML.

La confirmación recibida habilita P-03. Los PRs de las siguientes tareas no se
fusionan automáticamente. La evidencia original de esta página conserva su alcance;
frontend #9 incorporó además correcciones de reintentos de formularios y notificación
de revocación, con CI final de **274 pruebas aprobadas y una omitida**, análisis y APK
debug compilado. No equivale a ejecución en un teléfono físico.
