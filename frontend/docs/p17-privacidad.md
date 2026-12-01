# P-17: datos propios y borrado recuperable

Implementación para revisión sobre P-16. No certifica el 90% ni pruebas físicas.

En modo API, Perfil → Lo que Eunora conoce prepara JSON del servidor e historial
numérico local. Textos/notas solo al elegir la casilla: se agregan en el dispositivo
sin enviarlos por HTTP. Guardado Android con selector y copia explícita.
No se reutiliza el exportador de entrenamiento.

Eliminar exige confirmación. Se persiste primero una clave independiente y marca
en almacenamiento seguro, se detienen colas/captura/avisos y bloquean solicitudes
normales y nuevos perfiles. Una respuesta perdida se reconcilia mediante recibo;
solo 404 permite repetir el DELETE original. 401 no confirma borrado.
No se crean sesiones ni conceden consentimientos para reintentar.

La confirmación remota se persiste antes de limpiar: un fallo local puede
continuarse sin red al reiniciar. El éxito exige recibo y limpieza de credencial,
textos/notas, memoria, colas/versiones, historial, agregados e identidad local.
Conserva particiones de otros servidores/perfiles. Android deshabilita backup y
transferencia automática. Copias exportadas quedan bajo control de la persona.

Recibos recuperables: 30 días. Desconocido/vencido no implica borrado confirmado.
Conservar instalación mientras se resuelve. Política: métricas/foco terminado/
pausas terminadas/bienestar 90 días; candidatos/backups/recibos 30 días.
Otros datos hasta eliminación. Revocar no desentrena modelos existentes.

El backend detalla retención, procedencia, cuarentena de restauración y revisión
de modelos en docs/p17-privacidad-retencion.md. La operación real pertenece a P-18.
Email/contraseña y Google están **pendientes** en [PENDIENTES.md](PENDIENTES.md).

## Validación local

- Seis pruebas P-17 aprobadas: respuesta perdida/reinicio, fallo previo al DELETE,
  limpieza local fallida, 401 sin recibo, exportación opcional y pantalla a 320 px.
- 21 casos de colas P-16, 46 de cliente/foco y 103 regresiones seleccionadas
  aprobados. Se reejecutaron solo los casos que necesitaron corrección.
- Formato de lib/test y flutter analyze aprobados.
- Build, suite completa y pruebas nativas/emuladores 24/33/36 quedan en el CI
  normal del PR; sin polling, reejecuciones manuales ni pruebas físicas.
