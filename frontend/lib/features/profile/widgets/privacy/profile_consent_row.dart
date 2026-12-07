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
    final needsUsageRenewal =
        usage &&
        state['is_active'] == true &&
        !ApiSettings.hasGeneralUsageConsent(state);
    final (title, description, icon, notice) = switch (type) {
      'wellbeing_history' => (
        'Historial de bienestar',
        'Sincroniza ánimo y energía automáticamente. Nunca tus notas.',
        'features/info',
        'Opcional: ánimo y energía 1–5, fecha y zona. Los nuevos registros se sincronizan automáticamente si tu autorización ya estaba vigente al capturarlos y sigue siendo la misma al enviarlos. Los envíos pendientes se reintentan al abrir el historial. Si no se puede comprobar la autorización al guardar, el registro queda solo en el dispositivo. Una nueva autorización no comparte registros anteriores. Nunca se envían notas ni se usan estos datos para entrenamiento. Retención remota de 90 días; revocar detiene nuevos envíos y conserva la historia hasta borrado o vencimiento.',
      ),
      'model_training' => (
        'Ayudar a mejorar las intervenciones',
        'Permite utilizar tus respuestas para mejorar futuras versiones del modelo. Esta elección es opcional.',
        'features/info',
        'Autoriza el uso de registros agregados consentidos para entrenamiento futuro. No activa un modelo. Es independiente del consentimiento para procesar estadísticas de uso.',
      ),
      _ => (
        'Estadísticas de uso',
        'Registra y comparte categorías, tiempos y aperturas durante el día.',
        'features/info',
        'Autoriza a Eunora a observar y compartir categorías, tiempos y aperturas agregados de otras apps durante el día, dentro y fuera de Enfoque, desde que aceptes, para estadísticas e intervenciones. No incluye contenido de apps, nombres de aplicaciones ni eventos individuales. La captura usa un aviso visible de Android y depende de permisos, conexión y disponibilidad; puede haber períodos sin cobertura. El registro se inicia automáticamente mientras esta autorización y los permisos estén vigentes. Puedes desactivar Estadísticas de uso para retirar tu autorización. Revocar detiene nuevos envíos, pero no borra el historial compartido. El entrenamiento requiere una autorización independiente.',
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
          ? 'Solo Enfoque. Toca la información para incluir el uso diario.'
          : description,
      value: value,
      onChanged: onChanged,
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
            if (stale || needsUsageRenewal)
              OutlinedButton(
                key: Key('renew-consent-$type'),
                onPressed: onChanged == null
                    ? null
                    : () {
                        Navigator.pop(c);
                        onChanged!(true);
                      },
                child: const Text('Aceptar el aviso vigente'),
              ),
          ],
        ),
      ),
    );
  }
}
