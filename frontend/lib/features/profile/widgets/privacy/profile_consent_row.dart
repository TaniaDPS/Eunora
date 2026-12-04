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
  });
  final Json state;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool pending;
  final bool grouped;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final type = state['consent_type'] as String;
    final (title, description, icon, notice) = switch (type) {
      'wellbeing_history' => (
        'Historial de bienestar',
        'Comparte ánimo y energía al guardar. Nunca tus notas.',
        'features/info',
        'Opcional: ánimo y energía 1–5, fecha y zona. Con tu autorización vigente, al guardar un nuevo registro se comparten estos valores. Los registros anteriores que guardaste solo en el dispositivo no se envían automáticamente. Sin notas ni entrenamiento. Retención remota de 90 días; revocar detiene nuevos envíos y conserva la historia hasta borrado o vencimiento.',
      ),
      'model_training' => (
        'Ayudar a mejorar las intervenciones',
        'Permite utilizar tus respuestas para mejorar futuras versiones del modelo. Esta elección es opcional.',
        'features/info',
        'Autoriza el uso de registros agregados consentidos para entrenamiento futuro. No activa un modelo. Es independiente del consentimiento para procesar estadísticas de uso.',
      ),
      _ => (
        'Estadísticas de uso',
        'Categorías y tiempos durante el enfoque, nunca el contenido.',
        'features/info',
        'Autoriza procesar categorías, tiempos y aperturas agregados para detectar diferencias con tu actividad declarada. No incluye contenido de apps, nombres de aplicaciones ni eventos individuales. El permiso Android no autoriza entrenamiento.',
      ),
    };
    final stale = state['is_active'] == true && state['is_current'] != true;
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
          : description,
      value: value,
      onChanged: onChanged,
      onInfo: () => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Text(notice, style: EunoraTypography.secondaryStyle),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cerrar'),
            ),
            if (stale)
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
