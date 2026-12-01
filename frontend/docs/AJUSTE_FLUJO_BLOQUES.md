# Enfoque/descanso: decisión explícita después del descanso

En el prototipo local de Eunora, cada bloque de enfoque tiene una duración configurada en 02.2; **no** se subdivide en mitades. La duración de descanso se aplica **entre** bloques.

## Flujo de navegación

1. 02.3 (`EunoraFocusTimerPage`) mide el enfoque con `FocusTimerController`.
2. Al completar el enfoque, `FocusSessionProgress.recordFocusBlock` registra el bloque y su duración una vez. Cuando el descanso es >0, se abre 02.4.
3. 02.4 (`EunoraFocusBreakPage`) mide el descanso. Cuando termina el reloj, muestra la pregunta **¿Quieres realizar otro bloque de enfoque?** y espera decisión explícita:
   - **Otro bloque** devuelve `FocusBreakResult.nextBlock` al temporizador.
   - **Ver resumen** devuelve `FocusBreakResult.finish`, que abre 02.5.
4. La opción **Saltar descanso** durante la cuenta permite avanzar inmediatamente al próximo bloque por decisión del usuario; **Terminar por hoy** permite ver resultados tras confirmar.
5. 02.5 (`EunoraFocusResultPage`) muestra el resumen acumulado. «Continuar con otro bloque» conserva el mismo `FocusSessionProgress`.

## Cálculo

- Un bloque completo suma 1 a `completedBlocks` y su duración a `focusDuration`.
- Un bloque interrumpido suma el tiempo efectivamente realizado, pero no un bloque completo.
- Los descansos no incrementan `focusDuration`.
- El progreso de tareas solo cambia cuando se marcan en 02.5; no es un resultado inferido del reloj.
- No existe persistencia real en el backend. Reiniciar o cerrar el flujo puede perder el resumen local.

## Alcance

No se alteraron los presets, el diseño de Figma, los activos gráficos, la navegación principal ni los contratos de FastAPI. Solo se corrigió la decisión al terminar el descanso y el conteo con descanso de cero minutos. Se incluyeron pruebas de regresión para los dos botones y el resumen acumulado.
