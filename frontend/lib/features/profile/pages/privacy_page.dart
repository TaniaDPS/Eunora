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
        noticeVersion: processing && granted
            ? ApiSettings.generalUsageNoticeVersion
            : state['required_notice_version'] as String,
        presentedGeneralUsage: processing && granted,
      );
      if (captureFailure != null) {
        throw const ApiException(
          null,
          'No se pudo confirmar la captura local.',
        );
      }
      if (processing && granted) {
        if (state['is_active'] == true) {
          // Renewing the notice must not undo a pending revocation guard.
          await widget.usageCapture?.refresh();
        } else {
          await widget.usageCapture?.resume();
        }
      }
    });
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
        final api = widget.settings!.api;
        final owner = await api.sessions.localProfileId();

        if (owner == null) {
          throw const ApiException(null, 'No pudimos confirmar tu perfil.');
        }

        await NotificationSettingsReturn.open(
          baseUrl: api.transport.baseUrl,
          target: 'profile',
          profileId: owner,
          platform: widget.reminders!.platform,
        );

        if (!mounted || await api.sessions.localProfileId() != owner) {
          return;
        }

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

  // Composición visual de la página.
  @override
  Widget build(BuildContext context) => EunoraProfileSubpage(
    title: 'Permisos',
    subtitle: 'Tú decides qué permisos conceder y qué datos compartir.',
    onTabSelected: widget.onTabSelected,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_api) _SettingsFeedback(busy: _busy, error: _error, onRetry: _load),
        _PermissionsCard(
          usagePermission: usagePermission,
          notificationsPermission: notificationsPermission,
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
        ),
        if (_api) ...[
          const SizedBox(height: 24),
          const _SectionTitle('Datos que quieres compartir'),
          const SizedBox(height: 8),
          const Text(
            'Son opcionales. Puedes cambiarlas cuando quieras. Los permisos del teléfono no autorizan compartir estos datos.',
          ),
          const SizedBox(height: 16),
          for (final state in _orderedConsentStates)
            EunoraProfileConsentRow(
              state: state,
              profilePresentation: false,
              value: state['is_active'] == true,
              onChanged: _busy || _error != null
                  ? null
                  : (value) => _setConsent(state, value),
            ),
        ],
        const SizedBox(height: 12),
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

  List<Json> get _orderedConsentStates {
    final order = ApiSettings.onboardingConsentTypes;
    final states = _consents
        .where((s) => s['consent_type'] != 'privacy_notice')
        .toList();
    states.sort((a, b) {
      final aIndex = order.indexOf(a['consent_type'] as String? ?? '');
      final bIndex = order.indexOf(b['consent_type'] as String? ?? '');
      return (aIndex < 0 ? order.length : aIndex).compareTo(
        bIndex < 0 ? order.length : bIndex,
      );
    });
    return states;
  }
}
