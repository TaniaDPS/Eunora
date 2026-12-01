# ADR-0003: Detección provisional intención–comportamiento

## Estado

Las reglas siguen siendo provisionales. BE-S07 tiene implementación técnica revisada; BE-S17/18/19 incorporaron entrenamiento técnico, inferencia optativa y extracción consentida. Random Forest no está aprobado para uso real; BE-S20 y BE-S21 siguen pendientes.

## Contrato

`DetectionInput` contiene categoría declarada y observada, duración de ventana, duración observada, duración planificada derivada, aperturas agregadas, tipo/validez de contexto y versión de taxonomía.

`rules-v1.1` solo puede intervenir con contexto válido, categorías conocidas y distintas, duración mínima y una señal de proporción o aperturas. Los valores iniciales —300 segundos, 20 % de ventana, 20 % de duración planificada y 3 aperturas— son supuestos técnicos configurables, no umbrales científicos.

`SafeDetectionStrategy` transforma fallos en `strategy_unavailable` sin intervención. Cada métrica conserva la versión y decisión, incluso cuando no se interviene.

## Futuro

La interfaz admite reglas por defecto y Random Forest optativo con artefacto validado; no hay activación real aprobada. BE-S22 conserva variables, artefactos y snapshots; la incorporación de dirección personal a IA corresponde a BE-S20. XGBoost y LLM no se incorporan aquí.
