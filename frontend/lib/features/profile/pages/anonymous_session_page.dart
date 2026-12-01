part of '../profile.dart';

class _AnonymousSessionPage extends StatefulWidget {
  const _AnonymousSessionPage({required this.sessions, this.onTabSelected});
  final AnonymousSessions sessions;
  final ValueChanged<int>? onTabSelected;

  @override
  State<_AnonymousSessionPage> createState() => _AnonymousSessionPageState();
}

class _AnonymousSessionPageState extends State<_AnonymousSessionPage> {
  bool _busy = false;
  String? _message;

  Future<void> _run(Future<void> Function() operation, String success) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await operation();
      if (mounted) setState(() => _message = success);
    } catch (error) {
      if (mounted) {
        setState(
          () => _message = error is ApiException ? error.message : 'No pudimos guardar el estado de la sesión. Conservamos la credencial para reintentar.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Cerrar esta sesión anónima?'),
        content: const Text(
          'Se revocará la credencial de este dispositivo. Tus datos no se borrarán del servidor. Sin otra credencial no podrás recuperar este perfil. Cerrar sesión no equivale a borrar tus datos.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _run(
        widget.sessions.revoke,
        'Sesión cerrada. Los datos del servidor no se han borrado.',
      );
    }
  }

  @override
  Widget build(BuildContext context) => EunoraProfileSubpage(
    title: 'Sesión y acceso',
    subtitle: 'Usas Eunora sin una cuenta.',
    onTabSelected: widget.onTabSelected,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const EunoraProfileInfoCard(
          iconPath: _accessIcon,
          title: 'Sesión anónima',
          text: 'La credencial se guarda de forma segura en este dispositivo y permite volver a tu perfil al reiniciar. Si desinstalas la app o pierdes esa credencial, no podrás recuperar el acceso anónimo. Puedes vincular una cuenta por correo antes de perderla. Google todavía no está disponible.',
          color: EunoraTokens.teal50,
          borderColor: EunoraTokens.teal300,
        ),
        const SizedBox(height: 12),
        const EunoraProfileInfoCard(
          iconPath: _securityIcon,
          text: 'Los títulos y notas privados permanecen en este dispositivo. Los registros autorizados del perfil se guardan en el servidor; eso no constituye un respaldo recuperable entre dispositivos.',
        ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          key: const Key('rotate-anonymous-session'),
          onPressed: _busy || widget.sessions.canStartNew
              ? null
              : () => _run(
                  widget.sessions.rotate,
                  'Credencial renovada. Conservas el mismo perfil.',
                ),
          icon: const Icon(Icons.refresh),
          label: const Text('Renovar credencial'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('revoke-anonymous-session'),
          onPressed: _busy || widget.sessions.canStartNew ? null : _close,
          icon: const Icon(Icons.logout),
          label: const Text('Cerrar sesión anónima'),
        ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(_message!, key: const Key('anonymous-session-result')),
          ),
      ],
    ),
  );
}
