part of '../profile.dart';

class EunoraPrivacyPage extends StatefulWidget {
  const EunoraPrivacyPage({
    super.key,
    required this.usagePermission,
    required this.onUsagePermissionChanged,
    this.onTabSelected,
    this.settings,
    this.usageCapture,
    this.reminders,
    this.privacy,
  });

  final bool usagePermission;
  final ValueChanged<bool> onUsagePermissionChanged;
  final ValueChanged<int>? onTabSelected;
  final ApiSettings? settings;
  final UsageCaptureController? usageCapture;
  final LocalReminders? reminders;
  final ProfilePrivacy? privacy;

  @override
  State<EunoraPrivacyPage> createState() => _EunoraPrivacyPageState();
}

class _EunoraPrivacyPageState extends State<EunoraPrivacyPage>
    with WidgetsBindingObserver {
  // Estado local de los permisos.
  late bool usagePermission;
  bool notificationsPermission = _ProfileDefaults.notificationsPermission;
  bool calendarPermission = _ProfileDefaults.calendarPermission;
  bool _busy = false;
  String? _error;
  List<Json> _consents = [];
  Json _usage = {}, _notifications = {};
  bool get _api => widget.settings != null;

  // Ciclo de vida.
  @override
  void initState() {
    super.initState();
    usagePermission = widget.usagePermission;
    WidgetsBinding.instance.addObserver(this);
    if (_api) {
      usagePermission = false;
      notificationsPermission = false;
      calendarPermission = false;
      _load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_api && state == AppLifecycleState.resumed && !_busy) _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Read the phone even if the server cannot return the profile choices.
      final profile = await widget.settings!.api.sessions
          .localProfileId()
          .catchError((Object _) => null);
      final owner = profile == null
          ? null
          : '${widget.settings!.api.transport.baseUrl}#$profile';
      final usage =
          await widget.usageCapture?.platform
              .status(owner)
              .catchError(
                (Object _) => <String, dynamic>{'permission': 'unknown'},
              ) ??
          {'permission': 'unsupported'};
      final notifications =
          await widget.reminders?.platform.status().catchError(
            (Object _) => <String, dynamic>{'permission': 'unknown'},
          ) ??
          {'permission': 'unsupported'};
      if (!mounted) return;
      setState(() {
        _usage = usage;
        _notifications = notifications;
        usagePermission = usage['permission'] == 'granted';
        notificationsPermission = notifications['permission'] == 'granted';
      });
      final consents = await widget.settings!.consents();
      if (mounted) setState(() => _consents = consents);
    } catch (error) {
      if (mounted) setState(() => _error = _settingsError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    Object? failure;
    try {
      await action();
    } catch (error) {
      failure = error;
    }
    if (!mounted) return;
    await _load();
    if (mounted && failure != null) {
      setState(() => _error = _settingsError(failure!));
    }
  }

  Future<void> _setConsent(Json state, bool granted) async {
    if (granted) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('¿Confirmar este consentimiento?'),
          content: const Text(
            'Es opcional e independiente de los permisos de Android. Revisa el aviso en el icono de información antes de aceptar.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Aceptar'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
    }
    await _run(() async {
      final processing = state['consent_type'] == 'usage_metrics_processing';
      Object? captureFailure;
      if (processing && !granted) {
        try {
          await widget.usageCapture?.pause();
        } catch (error) {
          captureFailure = error;
        }
      }
      await widget.settings!.setConsent(
        state['consent_type'] as String,
        granted,
        noticeVersion: state['required_notice_version'] as String,
      );
      if (captureFailure != null) {
        throw const ApiException(
          null,
          'No se pudo confirmar la captura local.',
        );
      }
      if (processing && granted) await widget.usageCapture?.resume();
    });
  }

  void _openData() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => EunoraProfileDataPage(
          privacy: widget.privacy!,
          onTabSelected: widget.onTabSelected,
        ),
      ),
    );
  }

  // Acciones del usuario.
  Future<void> _setUsagePermission(bool value) async {
    if (_api) {
      await _run(widget.usageCapture!.platform.openSettings);
      return;
    }
    final accepted =
        !value ||
        await _requestSimulatedPermission(
          context,
          title: 'Permitir uso de apps',
          text: 'Eunora podrá considerar tiempo en pantalla y patrones, pero nunca leerá el contenido de tus aplicaciones.',
        );
    if (!accepted || !mounted) return;
    setState(() => usagePermission = value);
    widget.onUsagePermissionChanged(value);
  }

  Future<void> _setNotificationsPermission(bool value) async {
    if (_api) {
      await _run(() async {
        await widget.reminders!.platform.openSettings();
        await widget.reminders?.refresh();
      });
      return;
    }
    final accepted =
        !value ||
        await _requestSimulatedPermission(
          context,
          title: 'Permitir notificaciones',
          text:
              'Eunora podrá mostrar pausas y recordatorios que tú configures.',
        );
    if (!accepted || !mounted) return;
    setState(() => notificationsPermission = value);
  }

  Future<void> _setCalendarPermission(bool value) async {
    final accepted =
        !value ||
        await _requestSimulatedPermission(
          context,
          title: 'Permitir calendario',
          text: 'Eunora usará horarios para ayudarte a planificar, sin modificar eventos sin tu confirmación.',
        );
    if (!accepted || !mounted) return;
    setState(() => calendarPermission = value);
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Eliminar datos locales?'),
        content: const Text(
          'Esta acción quitará los datos guardados en este dispositivo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: EunoraTokens.attention,
            ),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (result == true && context.mounted) {
      await _showMessage(
        context,
        'Datos eliminados',
        'La acción está simulada y queda preparada para el backend.',
      );
    }
  }

  // Composición visual de la página.
  @override
  Widget build(BuildContext context) => EunoraProfileSubpage(
    title: 'Privacidad y permisos',
    subtitle: 'Tú decides qué permisos conceder y qué datos compartir.',
    onTabSelected: widget.onTabSelected,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_api) _SettingsFeedback(busy: _busy, error: _error, onRetry: _load),
        _PermissionsCard(
          usagePermission: usagePermission,
          notificationsPermission: notificationsPermission,
          calendarPermission: calendarPermission,
          apiMode: _api,
          usageStatus: _api
              ? _usage['permission'] as String? ?? 'checking'
              : null,
          notificationsStatus: _api
              ? _notifications['permission'] as String? ?? 'checking'
              : null,
          onUsageChanged:
              _api &&
                  (_busy ||
                      widget.usageCapture == null ||
                      _usage['permission'] == 'unsupported')
              ? null
              : _setUsagePermission,
          onNotificationsChanged:
              _api &&
                  (_busy ||
                      widget.reminders == null ||
                      _notifications['permission'] == 'unsupported')
              ? null
              : _setNotificationsPermission,
          onCalendarChanged: _api ? null : _setCalendarPermission,
        ),
        if (_api) ...[
          const SizedBox(height: 12),
          const _SectionTitle('Datos que quieres compartir'),
          const Text(
            'Elige qué datos puede procesar Eunora. El permiso de Android por sí solo no autoriza el envío de datos.',
          ),
          for (final state in _consents.where(
            (s) => s['consent_type'] != 'privacy_notice',
          ))
            EunoraProfileConsentRow(
              state: state,
              value: state['is_active'] == true,
              onChanged: _busy || _error != null
                  ? null
                  : (value) => _setConsent(state, value),
            ),
        ],
        const SizedBox(height: 12),
        const _SectionTitle('Control de tus datos'),
        const SizedBox(height: 8),
        _ControlRow(
          iconPath: _pauseIcon,
          iconColor: const Color(0xFFD5A638),
          title: 'Pausar recolección',
          subtitle: 'Detén temporalmente el registro',
          actionLabel: _api && _usage['paused'] == true ? 'Reanudar' : 'Pausar',
          onTap: _api
              ? (_busy ||
                        widget.usageCapture == null ||
                        _usage['permission'] == 'unsupported'
                    ? null
                    : () => _run(
                        _usage['paused'] == true
                            ? widget.usageCapture!.resume
                            : widget.usageCapture!.pause,
                      ))
              : () => _showMessage(
                  context,
                  'Pausar recolección',
                  'El registro se puede detener temporalmente cuando lo necesites.',
                ),
        ),
        _ControlRow(
          iconPath: _downloadIcon,
          iconColor: const Color(0xFF6EA9BF),
          title: 'Descargar una copia',
          subtitle: 'Lleva tus datos contigo',
          actionLabel: 'Exportar',
          onTap: _api
              ? (_busy || widget.privacy == null ? null : _openData)
              : () => _showMessage(
                  context,
                  'Descargar mis datos',
                  'La acción quedará conectada al endpoint de datos de perfil.',
                ),
        ),
        _ControlRow(
          iconPath: _trashIcon,
          iconColor: const Color(0xFFB56E78),
          title: _api
              ? 'Eliminar perfil y datos'
              : 'Borrar datos del dispositivo',
          subtitle: _api
              ? 'Revisa y confirma antes de borrar'
              : 'Elimina tu historial local',
          actionLabel: 'Borrar',
          danger: true,
          onTap: _api
              ? (_busy || widget.privacy == null ? null : _openData)
              : () => _confirmDelete(context),
        ),
        if (_api && widget.usageCapture != null)
          TextButton.icon(
            icon: const Icon(Icons.info_outline),
            label: const Text('Información sobre la captura'),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Captura durante el foco'),
                content: SizedBox(
                  width: 400,
                  child: SingleChildScrollView(
                    child: UsageCapturePanel(controller: widget.usageCapture!),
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
          ),
        const SizedBox(height: 10),
        const EunoraProfileInfoCard(
          iconPath: _sparklesIcon,
          title: 'Eunora no lee el contenido',
          text: 'No accedemos a tus mensajes, contraseñas ni contenido de tus aplicaciones.',
          color: EunoraTokens.purple50,
          borderColor: EunoraTokens.purple300,
        ),
      ],
    ),
  );
}
