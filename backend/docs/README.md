# Documentación del backend de Eunora

Eunora es el nombre del producto. Los nombres técnicos del paquete y del despliegue
siguen usando Bienestar Digital; su cambio global no forma parte de BE-S22.

## Arquitectura

- [Arquitectura y flujo de detección](architecture.md).
- [Cobertura del producto frente a Figma](product-backend-coverage.md).

## ADR

- [0001: límite de datos y texto local](adr/0001-data-boundary.md).
- [0002: identidad anónima y eliminación](adr/0002-anonymous-identity-and-deletion.md).
- [0003: estrategia de detección](adr/0003-detection-strategy.md).
- [0004: alcance y numeración](adr/0004-scope-and-numbering.md).
- [0005: intención personal y técnica](adr/0005-guiding-intentions.md).
- [0006: hábitos, privacidad y programación](adr/0006-habit-storage-and-scheduling.md).
- [0007: objetivos, tareas y privacidad](adr/0007-goals-tasks-and-local-content.md).

## Contratos y funcionalidades

- [BE-7 — Aceptación de intervenciones en modo sombra](be7-ml-shadow-mode.md).

- [Preferencias y frecuencias BE-10: transición e integración frontend](intervention-preferences.md).
- [Validación técnica BE-10](validacion-be10.md).

- [Entrega segura de intervenciones BE-3 e integración Kotlin/Flutter](intervention-delivery.md).
- [Validación técnica BE-3](validacion-be3.md).
- [Captura general de uso: contrato BE-8 y transición Kotlin/Flutter](general-usage-context.md).
- [Alcance del consentimiento BE-8: corrección P1 y coordinación Perfil/onboarding/captura](general-usage-consent-scope.md).
- [Validación técnica BE-8](validacion-be8.md).

- [Cola móvil y garantías de reintento P-16](p16-sync.md).
- [Avisos locales Android y validación P-15](validacion-p15.md).

- [Mensajes contextuales y sugerencias por reglas (P-14)](support-context-contract.md).
- [Validación técnica P-14](validacion-p14.md).

- [Analítica real y fuentes históricas (P-13)](analytics-contract.md).
- [Validación técnica P-13](validacion-p13.md).

- [Bienestar numérico optativo y retención (P-12)](wellbeing-contract.md).
- [Validación de P-12](validacion-p12.md).

- [Inventario HTTP generado desde OpenAPI](api-inventory.md).
- [Objetivos y tareas (BE-S24)](goals.md).

- [Hábitos y cumplimiento (BE-S23)](habits.md).

- [Intenciones personales, idempotencia y frecuencia](guiding-intentions.md).
- [Actualización de intenciones técnicas](intention-update.md) y [estados](intention-states.md).
- [Foco y coherencia con intenciones](focus-intention-invariants.md).
- [Inicio de foco y recuperación idempotente](focus-start-idempotency.md).
- [Contrato completo de foco: pausas, descansos, historia y fin recuperable](focus-contract.md).
- [Métricas antiguas](old-metrics.md) y [ventanas superpuestas](metric-overlaps.md).
- [Errores HTTP](api-errors.md).

## Privacidad y seguridad

- [Consentimientos versionados](consent-versioning.md).
- [Configuración de producción](production-security.md).
- [Límites de solicitudes](rate-limiting.md).

## Operación

- [Inicio, configuración y validación](../README.md).
- [Colección Postman ejecutable y diagnóstico de pruebas](postman/README.md).
- [Probar el frontend Flutter con el backend local](frontend-local.md).
- [Auditoría funcional conjunta de frontend Android y backend](auditoria-frontend-backend.md).
- [Monitoreo y alertas](monitoring-operations.md).
- [Despliegue y recuperación](deployment-recovery.md).
- [Migraciones heredadas y head vigente](legacy-category-migration.md).

## Trazabilidad y estado funcional

- [Matriz histórica y actualización BE-S22](traceability.md).
- [Cobertura actual del producto](product-backend-coverage.md).
- [Plan de implementación al 90% y machine learning](plan-90-aplicacion-y-ml.md).
- [P-00: contrato de entrega anónima, matriz y decisiones de datos](release-anonima-v1.md).
- [P-01: validación de calidad, contratos y migraciones](validacion-p01.md).
- [P-02: entrada anónima y sesión persistente](validacion-p02.md).
- [P-03: onboarding, consentimiento y preferencias persistentes](validacion-p03.md).
- [P-04: validación del contrato backend de foco](validacion-p04.md).
- [Limitaciones, evidencia histórica y pendientes](limitations-and-risks.md).

La evidencia PostgreSQL de BE-S22 corresponde al CI del PR, no a una ejecución local.
BE-S20 y BE-S21 permanecen pendientes. Random Forest no está aprobado para uso real.

BE-S23 agrega nueve operaciones y el head `20261029_0009`; las validaciones PostgreSQL corresponden al CI del PR. Véanse [hábitos](habits.md) y [trazabilidad](traceability.md).

BE-S24 agrega diez operaciones protegidas y el head `20261030_0010` desde `0009`. Contrato en [objetivos y tareas](goals.md); resultados locales y evidencia CI se distinguen en [trazabilidad](traceability.md).

BE-S25: [agenda, calendario y sin horario](agenda.md), [ADR-0008](adr/0008-local-agenda-projections-and-privacy.md). Ocho operaciones protegidas y head `20261102_0011` desde `0010`. PostgreSQL se ejecuta en CI.

BE-S26 continúa el [contrato de agenda](agenda.md#replanificación-revisable-be-s26):
conflictos, preview sin escritura, alternativas y aplicación exacta e idempotente.
Head al entregar BE-S26: `20261102_0012`; las pruebas PostgreSQL se ejecutan en CI.

BE-S27: [API de mensajes personales](../README.md), con momentos, active y referencias
propias a GuidingIntention/Goal; head al entregar BE-S27 `20261102_0014`.

P-03 añade preferencias y PATCH parcial; head al entregar `20261107_0015`.
P-04 añade eventos y recuperación de foco; head actual `20261107_0016`.
