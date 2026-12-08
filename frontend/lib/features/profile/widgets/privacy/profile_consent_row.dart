part of '../../profile.dart';

/// The same purpose, current notice and renewal action in onboarding and Privacy.
class EunoraProfileConsentRow extends StatelessWidget {
  const EunoraProfileConsentRow({
    super.key,
    required this.state,
    required this.value,
    required this.onChanged,
    this.pending = false,
    this.grouped = false,
    this.compact = false,
    this.profilePresentation = false,
  });
  final Json state;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool pending;
  final bool grouped;
  final bool compact;
  final bool profilePresentation;

  @override
  Widget build(BuildContext context) {
    final type = state['consent_type'] as String;
    final usage = type == 'usage_metrics_processing';
    final infoTooltip = switch (type) {
      'wellbeing_history' => 'Qué incluye tu historial de bienestar',
      'model_training' => 'Cómo se usan tus respuestas',
      _ => 'Qué datos de uso se comparten',
    };
    final needsUsageRenewal =
        usage &&
        state['is_active'] == true &&
        !ApiSettings.hasGeneralUsageConsent(state);
    final (title, description, icon, notice) = switch (type) {
      'wellbeing_history' => (
        'Historial de bienestar',
        'Sincroniza tus registros de ánimo y energía para consultarlos en tu historial. Tus notas no se comparten.',
        'features/info',
        'Es opcional. Si lo activas, Eunora comparte tus registros de ánimo y energía (escala de 1 a 5), junto con la fecha y zona horaria, para que puedas consultar tu historial y recibir resúmenes. Tus notas personales no se comparten. Los nuevos registros se sincronizan mientras la autorización esté vigente; los anteriores no se envían al activar esta opción. Los datos compartidos se conservan hasta 90 días. Desactivarlo detiene nuevos envíos, pero no borra automáticamente lo ya compartido.',
      ),
      'model_training' => (
        'Mejorar futuras sugerencias',
        'Permite usar respuestas autorizadas y agrupadas para mejorar futuras intervenciones. Es opcional.',
        'features/info',
        'Es opcional y está separado de las estadísticas de uso. Si lo activas, Eunora puede usar respuestas y resultados autorizados en forma agrupada para mejorar futuras sugerencias. No se usan tus notas personales ni se modifica tu experiencia actual por activar esta opción. Puedes desactivarla cuando quieras para detener usos futuros.',
      ),
      _ => (
        'Compartir estadísticas de uso',
        'Envía categorías y tiempos agregados de otras apps para mostrar tus patrones y ofrecer intervenciones.',
        'features/info',
        'Es opcional. Si lo activas, Eunora recibe categorías, tiempos y aperturas agregados de otras apps para mostrar tus patrones de uso y ofrecer intervenciones. No incluye contenido, mensajes, contraseñas ni eventos individuales. El permiso de uso del teléfono se gestiona por separado en “Permisos del dispositivo”. Puedes desactivarlo cuando quieras; eso detiene nuevos envíos, pero no borra automáticamente el historial ya compartido.',
      ),
    };
    final stale =
        (state['last_action'] == 'granted' || state['is_active'] == true) &&
        state['is_current'] != true;
    return EunoraProfileToggleRow(
      key: Key('consent-$type'),
      grouped: grouped,
      compact: compact,
      iconPath: 'assets/icons/$icon.png',
      title: title,
      subtitle: stale && pending
          ? 'Aceptación pendiente de guardar.'
          : stale
          ? 'El aviso cambió. Revisa y acepta para renovar.'
          : needsUsageRenewal && !pending
          ? 'Revisa esta opción para incluir también el uso cotidiano.'
          : description,
      value: value,
      onChanged: onChanged,
      infoTooltip: infoTooltip,
      onInfo: () => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Text(
              profilePresentation
                  ? switch (type) {
                      'wellbeing_history' => 'Si lo eliges, compartes tus registros de ánimo y energía, su fecha y zona horaria para consultar tu historial. Tus notas no se comparten. Los registros compartidos se conservan hasta 90 días. Puedes desactivar esta opción aquí; eso detiene nuevos envíos, pero no borra los registros anteriores.',
                      'model_training' => 'Permite utilizar los registros autorizados para mejorar futuras intervenciones. Es opcional e independiente de las estadísticas de uso. Puedes desactivarlo aquí para retirar tu autorización para usos futuros.',
                      _ => notice,
                    }
                  : notice,
              style: EunoraTypography.secondaryStyle,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      ),
    );
  }
}
