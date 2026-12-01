# ADR-0001: Límite de datos entre Android y backend

## Estado

Aceptado técnicamente; pendiente de validación normativa.

## Decisión

Los nombres y descripciones de intenciones permanecen en Android. El backend eliminó `Intention.title` y `FocusSession.activity`; conserva identificadores, categorías controladas, versión provisional, horarios y métricas derivadas.

Los contratos usan `extra="forbid"` y rechazan `title`, `activity`, `package_name`, eventos detallados, contenido de notificaciones, Android ID y cualquier campo adicional. Los textos de ejercicios e intervenciones son contenido fijo del servidor, no entrada libre del usuario.

BE-S27 autoriza explícitamente persistir `PersonalMessage.content` (1–120 caracteres)
en un recurso propio del perfil. Es una excepción acotada para mensajes escritos por
la persona; no modifica intervenciones ni habilita análisis de su texto por IA.
Sus momentos, estado activo y UUID opcionales de GuidingIntention/Goal son configuración;
no se aceptan ni almacenan intentionTitle/goalTitle o nombres de esos recursos.

## Consecuencia

Reduce datos personales accidentales y evita reconstruir un historial detallado. Android debe mantener la presentación local y el backend no puede auditar los eventos originales.
