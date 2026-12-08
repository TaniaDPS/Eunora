part of '../profile.dart';

class EunoraProfilePage extends StatefulWidget {
  const EunoraProfilePage({
    super.key,
    required this.onTabSelected,
    this.userStore,
    this.onOpenInterventionsHistory,
    this.sessions,
    this.api,
    this.usageCapture,
    this.reminders,
    this.privacy,
    this.historyRepository,
  });

  final ValueChanged<int> onTabSelected;
  final EunoraUserStore? userStore;
  final Future<void> Function()? onOpenInterventionsHistory;
  final AnonymousSessions? sessions;
  final ApiClient? api;
  final UsageCaptureController? usageCapture;
  final LocalReminders? reminders;
  final ProfilePrivacy? privacy;
  final AnalyticsHistoryRepository? historyRepository;

  @override
  State<EunoraProfilePage> createState() => _EunoraProfilePageState();
}

class _EunoraProfilePageState extends State<EunoraProfilePage> {
  AnalyticsReportData? _report;
  bool _statsFailed = false;
  Future<void> _loadStats() async {
    if (widget.historyRepository == null) return;
    try {
      final report = await widget.historyRepository!.loadReport();
      if (mounted) {
        setState(() {
          _report = report;
          _statsFailed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _statsFailed = true);
    }
  }

  // Estado y datos derivados.
  late final EunoraUserStore _userStore;

  String get name => _userStore.displayName;
  AnonymousSessions? get _sessions => widget.api?.sessions ?? widget.sessions;
  bool get _hasAccount => _sessions == null
      ? _userStore.hasAccount
      : _sessions!.accountEmail != null && !_sessions!.canStartNew;

  // Ciclo de vida.
  @override
  void initState() {
    super.initState();
    _userStore = widget.userStore ?? EunoraUserStore.shared;
    _userStore.addListener(_handleUserChanged);
    _sessions?.addListener(_handleUserChanged);
    _loadStats();
  }

  @override
  void didUpdateWidget(covariant EunoraProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.api?.sessions ?? oldWidget.sessions;
    if (previous != _sessions) {
      previous?.removeListener(_handleUserChanged);
      _sessions?.addListener(_handleUserChanged);
    }
  }

  @override
  void dispose() {
    _userStore.removeListener(_handleUserChanged);
    _sessions?.removeListener(_handleUserChanged);
    super.dispose();
  }

  void _handleUserChanged() {
    if (mounted) setState(() {});
  }

  // Navegación y acciones del usuario.
  void _open(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  Future<void> _editName() async {
    final controller = TextEditingController(
      text: _userStore.savedDisplayName ?? '',
    );
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Editar nombre'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(
            labelText: 'Nombre visible',
            hintText: 'Ejemplo: Alex',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (result != null && result.isNotEmpty && mounted) {
      try {
        await _userStore.saveProfileName(result, _sessions);
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                error is ApiException
                    ? error.message
                    : 'No pudimos guardar el nombre. Reintenta.',
              ),
            ),
          );
        }
      }
    }
  }

  // Composición visual de la página.
  @override
  Widget build(BuildContext context) => _ProfileShell(
    onTabSelected: widget.onTabSelected,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ProfileHeader(
          title: 'Perfil',
          subtitle: 'Tu espacio de control y bienestar.',
          onBack: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              widget.onTabSelected(0);
            }
          },
          trailing: TextButton(
            onPressed: _editName,
            style: TextButton.styleFrom(
              foregroundColor: EunoraTokens.brandPurple,
              minimumSize: const Size(44, 28),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: Text(
              'Editar',
              style: EunoraTypography.captionStyle.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
        _ProfileHero(name: name, hasAccount: _hasAccount, onTap: _editName),
        const SizedBox(height: 9),
        const _SectionTitle('Tu recorrido'),
        const SizedBox(height: 11),
        _JourneyStats(report: _report, apiMode: widget.api != null),
        if (_statsFailed)
          TextButton(
            onPressed: _loadStats,
            child: const Text('No pudimos cargar las estadísticas. Reintentar'),
          ),
        const SizedBox(height: 17),
        const _SectionTitle('Privacidad y control'),
        const SizedBox(height: 9),
        _SummaryRow(
          iconPath: _securityIcon,
          title: 'Permisos',
          subtitle: 'Revisa qué puede usar Eunora',
          value: widget.api == null
              ? _ProfileDefaults.activePermissions
              : 'Revisar',
          onTap: () => _open(
            EunoraPrivacyPage(
              usagePermission: true,
              onUsagePermissionChanged: (_) {},
              settings: widget.api == null ? null : ApiSettings(widget.api!),
              usageCapture: widget.usageCapture,
              reminders: widget.reminders,
              privacy: widget.privacy,
              onTabSelected: widget.onTabSelected,
            ),
          ),
        ),
        _SummaryRow(
          iconPath: _eunoraknowledgeIcon,
          title: 'Datos y privacidad',
          subtitle: 'Consulta y controla tus datos',
          value: widget.api == null ? _ProfileDefaults.dataStatus : 'Revisar',
          onTap: () => _open(
            widget.privacy == null
                ? EunoraDataPage(onTabSelected: widget.onTabSelected)
                : EunoraProfileDataPage(
                    privacy: widget.privacy!,
                    usageCapture: widget.usageCapture,
                    onTabSelected: widget.onTabSelected,
                  ),
          ),
        ),
        _SummaryRow(
          iconPath: _accessIcon,
          title: 'Cuenta y acceso',
          subtitle: _hasAccount && _sessions?.accountEmail != null
              ? _sessions!.accountEmail!
              : _sessions == null
              ? 'Modo local en este dispositivo'
              : 'Sesión anónima en este dispositivo',
          value: _hasAccount ? 'Conectada' : 'Sin cuenta',
          onTap: () => _open(
            EunoraAccountPage(
              onTabSelected: widget.onTabSelected,
              userStore: _userStore,
              sessions: _sessions,
              api: widget.api,
            ),
          ),
        ),
        const SizedBox(height: 11),
        const _SectionTitle('Preferencias'),
        const SizedBox(height: 9),
        _SummaryRow(
          iconPath: _notificationIcon,
          title: 'Notificaciones',
          subtitle: 'Recordatorios y pausas suaves',
          value: widget.api == null
              ? _ProfileDefaults.notificationsStatus
              : 'Preferencia',
          onTap: () => _open(
            EunoraNotificationsPage(
              settings: widget.api == null ? null : ApiSettings(widget.api!),
              reminders: widget.reminders,
              onTabSelected: widget.onTabSelected,
              onOpenPermissions: () async {
                await Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => EunoraPrivacyPage(
                      usagePermission: true,
                      onUsagePermissionChanged: (_) {},
                      settings: widget.api == null
                          ? null
                          : ApiSettings(widget.api!),
                      usageCapture: widget.usageCapture,
                      reminders: widget.reminders,
                      privacy: widget.privacy,
                      onTabSelected: widget.onTabSelected,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        _SummaryRow(
          iconPath: _interventionIcon,
          title: 'Intervenciones y sugerencias',
          subtitle: 'Según tus preferencias',
          value: widget.api == null
              ? _ProfileDefaults.interventionsStatus
              : 'Configurar',
          onTap: () => _open(
            EunoraInterventionsPage(
              reminders: widget.reminders,
              settings: widget.api == null ? null : ApiSettings(widget.api!),
              onOpenHistory: widget.onOpenInterventionsHistory,
              onTabSelected: widget.onTabSelected,
            ),
          ),
        ),
      ],
    ),
  );
}
