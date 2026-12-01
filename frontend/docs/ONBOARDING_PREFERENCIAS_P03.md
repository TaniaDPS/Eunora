# P-03 — Onboarding y preferencias en modo API

Fecha: 7 de noviembre de 2026. Preparada para revisión; requiere el backend P-03.
Base: main `9bbe34b`, después de aceptar frontend #9/backend #36.

El onboarding conserva las elecciones antes del alta y retoma los ajustes si la
sesión ya existe tras una interrupción. Guarda áreas/frecuencia sin transmitir
títulos ni notas. El apodo anónimo permanece en el dispositivo. Solo las cuentas registradas
(correo o Google) guardan el nombre visible en el servidor. Al vincular el
perfil anónimo, se conserva el apodo local si corresponde. El consentimiento de procesamiento y el de entrenamiento
se muestran según el estado/versiones del servidor y se cambian por separado.
No se convierten en permisos Android ni se conceden al aceptar el aviso de privacidad.
Una respuesta perdida se reconcilia antes de repetir el mismo consentimiento.

Perfil abre controles API para privacidad, sugerencias y preferencia de avisos.
PATCH envía solo campos cambiados: conserva pausa, zona, quiet hours y cupo al
cambiar otro control. El estilo breve/reflexivo/práctico o desactivado corresponde
al contrato anon-v1. Desviación y habilitación se aplican en backend. Tiempo continuo
y patrones se identifican como pendientes; avisos y permisos Android siguen en P-15.
El interruptor demo de registro emocional no aparece en la entrada API (P-12).

La primera activación de intención usa la frecuencia de onboarding; las siguientes
conservan la frecuencia de la intención actual. El máximo manual no se restablece
por editar otro control; una nueva activación vuelve a aplicar 6/4/1, como el contrato.

El borrador sin secretos se guarda por URL del servidor en SharedPreferences y se
elimina al terminar o al comenzar explícitamente otro perfil. Los títulos privados
siguen separados por servidor/perfil en LocalContent. No se cambia el journal seguro
de credenciales de P-02 ni se crea una sesión por consultar preferencias antes del aviso.

Validación: pruebas de protocolo/UI de recuperación, fallos parciales, consentimiento
con respuesta perdida, cambio de versión, frecuencia y guardado
parcial/reapertura; además de suite completa, formato y análisis. Los resultados y CI
se registran en el PR. Esto no acredita ejecución en teléfono físico ni certifica
C01/C08 íntegros. Captura, foco remoto, avisos y ML conservan sus tareas posteriores.
