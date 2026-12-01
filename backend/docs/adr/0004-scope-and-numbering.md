# ADR-0004: Alcance verificable

## Estado

Actualizado tras BE-S14 con la fuente funcional proporcionada por el solicitante.

## Decisión

La fuente funcional autorizada es el **Anexo 3 — Catálogo de requerimientos e historias de usuario**, archivo `Anexo_3_Catalogo_de_requerimientos_e_historias_de_usuario.docx`. Sus nombres, historias, prioridades, 64 criterios de aceptación, 12 requerimientos no funcionales y 5 restricciones están trazados en [traceability.md](../traceability.md). El documento describe un catálogo inicial evolutivo; no aprueba por sí solo la taxonomía técnica ni los umbrales de detección.

Los requerimientos funcionales se expresan mediante **HU-01 a HU-20**, sin crear una serie RF separada. Se conservan **RNF-01 a RNF-12** y **R-01 a R-05**. Los RNF y restricciones no tienen prioridad ni criterios separados asignados; los criterios de las HU tampoco tienen código propio. La matriz identifica el archivo fuente y su SHA-256 para poder reproducir el contraste.

La ausencia de una copia Word independiente dentro del repositorio no impide establecer esa trazabilidad. La clasificación anterior como no trazables o candidatas a revisión por falta de fuente queda sustituida por el análisis de BE-S14. En particular, áreas de mejora (HU-03), foco (HU-08), preferencias (HU-14), ejercicios (HU-16), resumen (HU-17) y administración de datos (HU-19) tienen prioridad **Alta**; la candidatura previa de ejercicios a postergación no cambia esa prioridad.

Los estados de la matriz evalúan el aporte backend con sus pruebas y brechas, sin certificar el producto móvil completo. Las funciones pendientes, incluidas cuentas, recuperación/sincronización, check-in emocional, estilos y logros, se mantienen visibles. BE-S07 tiene implementación técnica revisada. Las reglas no son un modelo de IA; la integración optativa de Random Forest no está aprobada para uso real. BE-S20 y BE-S21 siguen pendientes.

## Mantenimiento de la decisión

Al evolucionar la fuente funcional, registrar su procedencia y actualizar las relaciones, prioridades y criterios exactos de la matriz. Mantener una copia independiente versionada facilitaría su distribución, pero no es una condición para reconocer la trazabilidad ya realizada. No se incorpora ni modifica el Word en esta corrección documental.
