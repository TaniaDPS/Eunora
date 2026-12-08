import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../core/theme/eunora_tokens.dart';

import '../widgets/onboarding_progress.dart';
import '../../../core/api/api_settings.dart';
import '../../profile/profile.dart' show EunoraProfileConsentRow;

enum EunoraPermissionType { appUsage, notifications, calendar }

enum EunoraPermissionStatus { granted, pending, notConnected, unavailable }

typedef EunoraPermissionRequester = Future<EunoraPermissionStatus?> Function(
  EunoraPermissionType permission,
  EunoraPermissionStatus currentStatus,
);

typedef EunoraPermissionStatusChanged = void Function(
  EunoraPermissionType permission,
  EunoraPermissionStatus status,
);

class EunoraOnboardingPermissionsPage extends StatefulWidget {
  const EunoraOnboardingPermissionsPage({
    super.key,
    this.onFinished,
    this.onBack,
    this.onPermissionRequested,
    this.onPermissionStatusChanged,
    this.loadStatuses,
    this.showCalendar = true,
    this.showDataChoices = false,
    this.initialDataChoices = const {},
    this.onDataChoicesChanged,
  });

  final void Function(BuildContext context)? onFinished;
  final VoidCallback? onBack;
  final EunoraPermissionRequester? onPermissionRequested;
  final EunoraPermissionStatusChanged? onPermissionStatusChanged;
  final Future<Map<EunoraPermissionType, EunoraPermissionStatus>> Function()?
  loadStatuses;
  final bool showCalendar;
  final bool showDataChoices;
  final Map<String, bool> initialDataChoices;
  final ValueChanged<Map<String, bool>>? onDataChoicesChanged;

  static const purple = Color(0xFF8A78C7);
  static const title = Color(0xFF26385A);
  static const secondary = Color(0xFF7C879A);
  static const cardSecondary = Color(0xFF5F708F);
  static const permissionsPath = 'assets/icons';

  @override
  State<EunoraOnboardingPermissionsPage> createState() =>
      _EunoraOnboardingPermissionsPageState();
}

class _EunoraOnboardingPermissionsPageState
    extends State<EunoraOnboardingPermissionsPage>
    with WidgetsBindingObserver {
  static const purple = EunoraOnboardingPermissionsPage.purple;
  static const title = EunoraOnboardingPermissionsPage.title;
  static const secondary = EunoraOnboardingPermissionsPage.secondary;
  static const permissionsPath =
      EunoraOnboardingPermissionsPage.permissionsPath;

  final Map<EunoraPermissionType, EunoraPermissionStatus> _statuses = {
    EunoraPermissionType.appUsage: EunoraPermissionStatus.granted,
    EunoraPermissionType.notifications: EunoraPermissionStatus.pending,
    EunoraPermissionType.calendar: EunoraPermissionStatus.notConnected,
  };

  late final Map<String, bool> _dataChoices = {
    for (final type in ApiSettings.onboardingConsentVersions.keys)
      type: widget.initialDataChoices[type] == true,
  };

  EunoraPermissionType? _requestingPermission;
  int _statusRevision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.loadStatuses != null || widget.showDataChoices) {
      _statuses[EunoraPermissionType.appUsage] = EunoraPermissionStatus.pending;
      _statuses[EunoraPermissionType.notifications] =
          EunoraPermissionStatus.pending;
      _readStatuses();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _readStatuses();
  }

  Future<void> _readStatuses() async {
    final loader = widget.loadStatuses;
    if (loader == null) return;
    final revision = ++_statusRevision;
    try {
      final statuses = await loader();
      if (!mounted || revision != _statusRevision) return;
      setState(() {
        _statuses[EunoraPermissionType.appUsage] =
            statuses[EunoraPermissionType.appUsage] ??
            EunoraPermissionStatus.pending;
        _statuses[EunoraPermissionType.notifications] =
            statuses[EunoraPermissionType.notifications] ??
            EunoraPermissionStatus.pending;
      });
    } catch (_) {
      if (!mounted || revision != _statusRevision) return;
      setState(() {
        _statuses[EunoraPermissionType.appUsage] =
            EunoraPermissionStatus.pending;
        _statuses[EunoraPermissionType.notifications] =
            EunoraPermissionStatus.pending;
      });
    }
  }

  Future<void> _requestPermission(EunoraPermissionType permission) async {
    if (_requestingPermission != null ||
        _statuses[permission] == EunoraPermissionStatus.unavailable) {
      return;
    }

    final currentStatus = _statuses[permission]!;
    final requester = widget.onPermissionRequested;
    EunoraPermissionStatus? newStatus;

    if (requester == null) {
      if (widget.showDataChoices || widget.loadStatuses != null) return;
      newStatus = await _showPermissionDecision(permission);
    } else {
      setState(() => _requestingPermission = permission);
      try {
        newStatus = await requester(permission, currentStatus);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text(
                  'No pudimos actualizar este permiso. Inténtalo nuevamente.',
                ),
              ),
            );
        }
        return;
      } finally {
        if (mounted) setState(() => _requestingPermission = null);
      }
    }

    if (widget.loadStatuses != null) {
      await _readStatuses();
      return;
    }
    final resolvedStatus = newStatus;
    if (!mounted || resolvedStatus == null || resolvedStatus == currentStatus) {
      return;
    }

    setState(() => _statuses[permission] = resolvedStatus);
    widget.onPermissionStatusChanged?.call(permission, resolvedStatus);
  }

  Future<EunoraPermissionStatus?> _showPermissionDecision(
    EunoraPermissionType permission,
  ) {
    final details = _permissionDetails(permission);

    return showModalBottomSheet<EunoraPermissionStatus>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          12,
          24,
          24 + MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFD8DDE6),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: 20),
            Container(
              width: 52,
              height: 52,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: details.iconBackground,
                shape: BoxShape.circle,
              ),
              child: Image.asset(
                details.iconPath,
                fit: BoxFit.contain,
                color: details.iconColor,
                colorBlendMode: details.iconColor == null
                    ? null
                    : BlendMode.srcIn,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              details.title,
              textAlign: TextAlign.center,
              style: EunoraTypography.pageTitleStyle.copyWith(
                color: title,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              details.prompt,
              textAlign: TextAlign.center,
              style: EunoraTypography.bodyStyle.copyWith(color: secondary),
            ),
            const SizedBox(height: 8),
            Text(
              'Por ahora esta elección es simulada y puedes cambiarla cuando quieras.',
              textAlign: TextAlign.center,
              style: EunoraTypography.captionStyle.copyWith(
                color: Color(0xFF9AA4B5),
              ),
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                key: const Key('permission-allow-button'),
                onPressed: () =>
                    Navigator.of(sheetContext)
                        .pop(EunoraPermissionStatus.granted),
                style: ElevatedButton.styleFrom(
                  backgroundColor: purple,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: const Text(
                  'Permitir',
                  style: EunoraTypography.cardTitleStyle,
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 42,
              child: TextButton(
                key: const Key('permission-deny-button'),
                onPressed: () =>
                    Navigator.of(sheetContext)
                        .pop(EunoraPermissionStatus.notConnected),
                style: TextButton.styleFrom(foregroundColor: secondary),
                child: const Text(
                  'No permitir',
                  style: EunoraTypography.cardTitleStyle,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String text) => Align(
    alignment: Alignment.centerLeft,
    child: Text(
      text,
      style: EunoraTypography.sectionTitleStyle.copyWith(color: title),
    ),
  );

  Widget _realPermission(EunoraPermissionType type) {
    final details = _permissionDetails(type);
    final usage = type == EunoraPermissionType.appUsage;
    return _PermissionCard(
      permission: type,
      height: 70,
      realStatus: true,
      background: usage ? const Color(0xFFF3F7FD) : const Color(0xFFFFF9F0),
      border: usage ? const Color(0xFFA9C8F2) : const Color(0xFFEBC879),
      title: details.title,
      description: usage
          ? 'Permite observar el uso de otras apps durante el día.'
          : 'Recibe recordatorios y sugerencias.',
      status: _statuses[type]!,
      iconBackground: details.iconBackground,
      iconColor: details.iconColor,
      iconPath: details.iconPath,
      isBusy: _requestingPermission != null,
      onPressed: () => _requestPermission(type),
    );
  }

  Widget _combinedPage() => Scaffold(
    backgroundColor: Colors.white,
    body: Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          'assets/images/backgrounds/06_botanical_background_onboarding.png',
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
        ),
        SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              // La página mantiene el botón fijo; en teléfonos altos también
              // usamos el espaciado compacto para que las opciones quepan sin
              // empujar el pie ni generar overflow visual.
              final compact = constraints.maxHeight < 900;
              final pad = constraints.maxWidth < 360 ? 18.0 : 24.0;
              return Padding(
                padding: EdgeInsets.fromLTRB(
                  pad,
                  compact ? 0 : 10,
                  pad,
                  compact ? 4 : 20,
                ),
                child: Column(
                  children: [
                    _Header(onBack: widget.onBack),
                    SizedBox(height: compact ? 0 : 12),
                    const EunoraOnboardingProgress(currentStep: 3),
                    SizedBox(height: compact ? 0 : 25),
                    Expanded(
                      child: SingleChildScrollView(
                        key: const Key('permissions-scroll'),
                        physics: const ClampingScrollPhysics(),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Tú tienes el control',
                              textAlign: TextAlign.center,
                              style: EunoraTypography.pageTitleStyle.copyWith(
                                color: title,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(height: compact ? 8 : 12),
                            Text(
                              'Eunora usa un modelo para sugerirte pausas. Tú decides qué permisos y datos compartir.',
                              textAlign: TextAlign.center,
                              style: EunoraTypography.bodyStyle.copyWith(
                                color: secondary,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _section('Permisos del teléfono'),
                            const SizedBox(height: 6),
                            _realPermission(EunoraPermissionType.appUsage),
                            const SizedBox(height: 6),
                            _realPermission(EunoraPermissionType.notifications),
                            const SizedBox(height: 10),
                            _section('Datos que quieres compartir'),
                            const SizedBox(height: 3),
                            Text(
                              'Los permisos del teléfono no autorizan compartir estos datos.',
                              style: EunoraTypography.captionStyle.copyWith(
                                color: secondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            for (final type
                                in ApiSettings.onboardingConsentTypes) ...[
                              EunoraProfileConsentRow(
                                compact: true,
                                state: {
                                  'consent_type': type,
                                  'is_active': false,
                                },
                                value: _dataChoices[type] ?? false,
                                onChanged: (value) {
                                  setState(() => _dataChoices[type] = value);
                                  widget.onDataChoicesChanged?.call(
                                    Map.of(_dataChoices),
                                  );
                                },
                              ),
                              if (type !=
                                  ApiSettings.onboardingConsentTypes.last)
                                const SizedBox(height: 6),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Son opcionales. Puedes cambiarlas cuando quieras. Los permisos del teléfono no autorizan compartir estos datos.',
                      textAlign: TextAlign.center,
                      style: EunoraTypography.captionStyle.copyWith(
                        color: secondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      key: const Key('permissions-continue-button'),
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: _requestingPermission != null
                            ? null
                            : () {
                                widget.onDataChoicesChanged?.call(
                                  Map.of(_dataChoices),
                                );
                                widget.onFinished?.call(context);
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: purple,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                          textStyle: EunoraTypography.cardTitleStyle,
                        ),
                        child: const Text('Guardar y continuar'),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (widget.showDataChoices) return _combinedPage();
    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/images/backgrounds/06_botanical_background_onboarding.png',
            fit: BoxFit.cover,
            alignment: Alignment.center,
            filterQuality: FilterQuality.high,
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxHeight < 700;
                final horizontalPadding = constraints.maxWidth < 360
                    ? 18.0
                    : 24.0;
                final cardHeight = compact ? 88.0 : 105.0;
                final cardGap = compact ? 14.0 : 20.0;
                final footerBottom = compact ? 12.0 : 20.0;

                return Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        physics: const ClampingScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                          horizontalPadding,
                          compact ? 4 : 10,
                          horizontalPadding,
                          8,
                        ),
                        child: Column(
                          children: [
                            _Header(onBack: widget.onBack),
                            SizedBox(height: compact ? 10 : 16),
                            const EunoraOnboardingProgress(currentStep: 3),
                            SizedBox(height: compact ? 20 : 30),
                            Text(
                              'Tú tienes el control',
                              textAlign: TextAlign.center,
                              style: EunoraTypography.pageTitleStyle.copyWith(
                                color: title,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(height: compact ? 8 : 10),
                            SizedBox(
                              width: 312,
                              child: Text(
                                'Estos permisos pertenecen a tu teléfono. Puedes continuar sin concederlos. '
                                'Después elegirás qué datos compartir con Eunora.',
                                textAlign: TextAlign.center,
                                style: EunoraTypography.bodyStyle.copyWith(
                                  color: secondary,
                                ),
                              ),
                            ),
                            SizedBox(height: compact ? 12 : 18),
                            _PermissionCard(
                              permission: EunoraPermissionType.appUsage,
                              height: cardHeight,
                              background: const Color(0xFFF3F7FD),
                              border: const Color(0xFFA9C8F2),
                              title: 'Uso de apps',
                              description: 'Permite observar el uso de otras apps durante el día.',
                              status: _statuses[EunoraPermissionType.appUsage]!,
                              iconBackground: const Color(0xFFE7F0FC),
                              iconColor: EunoraTokens.blue600,
                              iconPath: '$permissionsPath/navigation/graph.png',
                              isBusy:
                                  _requestingPermission ==
                                  EunoraPermissionType.appUsage,
                              onPressed: () => _requestPermission(
                                EunoraPermissionType.appUsage,
                              ),
                            ),
                            SizedBox(height: cardGap),
                            _PermissionCard(
                              permission: EunoraPermissionType.notifications,
                              height: cardHeight,
                              background: const Color(0xFFFFF9F0),
                              border: const Color(0xFFEBC879),
                              title: 'Notificaciones',
                              description:
                                  'Recibe recordatorios y sugerencias suaves.',
                              status:
                                  _statuses[EunoraPermissionType
                                      .notifications]!,
                              iconBackground: const Color(0xFFFFF0D4),
                              iconColor: EunoraTokens.amber600,
                              iconPath:
                                  '$permissionsPath/features/notification.png',
                              isBusy:
                                  _requestingPermission ==
                                  EunoraPermissionType.notifications,
                              onPressed: () => _requestPermission(
                                EunoraPermissionType.notifications,
                              ),
                            ),
                            if (widget.showCalendar) ...[
                              SizedBox(height: cardGap),
                              _PermissionCard(
                                permission: EunoraPermissionType.calendar,
                                height: cardHeight,
                                background: const Color(0xFFF7F5FF),
                                border: const Color(0xFFC8BFFF),
                                title: 'Calendario',
                                description: 'Ayuda a considerar tus actividades y adaptar tus sugerencias.',
                                status:
                                    _statuses[EunoraPermissionType.calendar]!,
                                iconBackground: const Color(0xFFEEE9FF),
                                iconColor: EunoraTokens.purple600,
                                iconPath:
                                    '$permissionsPath/navigation/calendar.png',
                                isBusy:
                                    _requestingPermission ==
                                    EunoraPermissionType.calendar,
                                onPressed: () => _requestPermission(
                                  EunoraPermissionType.calendar,
                                ),
                              ),
                            ],
                            SizedBox(height: compact ? 10 : 14),
                            _PermissionNote(compact: compact),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: horizontalPadding,
                      ),
                      child: Text(
                        'Tus datos y permisos están bajo tu control.',
                        textAlign: TextAlign.center,
                        style: EunoraTypography.captionStyle.copyWith(
                          color: secondary,
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        8,
                        horizontalPadding,
                        footerBottom,
                      ),
                      child: SizedBox(
                        key: const Key('permissions-continue-button'),
                        height: 48,
                        child: ElevatedButton(
                          onPressed: () => widget.onFinished?.call(context),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: purple,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                            textStyle: EunoraTypography.cardTitleStyle,
                          ),
                          child: const Text('Continuar'),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PermissionDetails {
  const _PermissionDetails({
    required this.title,
    required this.prompt,
    required this.iconBackground,
    required this.iconPath,
    this.iconColor,
  });

  final String title;
  final String prompt;
  final Color iconBackground;
  final String iconPath;
  final Color? iconColor;
}

_PermissionDetails _permissionDetails(EunoraPermissionType permission) {
  return switch (permission) {
    EunoraPermissionType.appUsage => const _PermissionDetails(
      title: 'Uso de apps',
      prompt: '¿Quieres permitir que Eunora observe el tiempo de uso de otras apps durante el día?',
      iconBackground: Color(0xFFE7F0FC),
      iconPath: 'assets/icons/navigation/graph.png',
      iconColor: EunoraTokens.blue600,
    ),
    EunoraPermissionType.notifications => const _PermissionDetails(
      title: 'Notificaciones',
      prompt: '¿Quieres recibir recordatorios y sugerencias suaves de Eunora?',
      iconBackground: Color(0xFFFFF0D4),
      iconPath: 'assets/icons/features/notification.png',
      iconColor: EunoraTokens.amber600,
    ),
    EunoraPermissionType.calendar => const _PermissionDetails(
      title: 'Calendario',
      prompt: '¿Quieres permitir que Eunora considere tus actividades para adaptar sus sugerencias?',
      iconBackground: Color(0xFFEEE9FF),
      iconPath: 'assets/icons/navigation/calendar.png',
      iconColor: EunoraTokens.purple600,
    ),
  };
}

class _PermissionStatusStyle {
  const _PermissionStatusStyle({
    required this.label,
    required this.background,
    required this.color,
    required this.iconPath,
  });

  final String label;
  final Color background;
  final Color color;
  final String iconPath;
}

_PermissionStatusStyle _permissionStatusStyle(EunoraPermissionStatus status) {
  return switch (status) {
    EunoraPermissionStatus.granted => const _PermissionStatusStyle(
      label: 'Concedido',
      background: Color(0xFFBFEDDD),
      color: Color(0xFF146A5C),
      iconPath: 'assets/icons/status/connected.png',
    ),
    EunoraPermissionStatus.pending => const _PermissionStatusStyle(
      label: 'Pendiente',
      background: Color(0xFFFFF4D8),
      color: Color(0xFFA8792F),
      iconPath: 'assets/icons/status/pending.png',
    ),
    EunoraPermissionStatus.unavailable => const _PermissionStatusStyle(
      label: 'No disponible',
      background: Color(0xFFE9EDF2),
      color: Color(0xFF5F708F),
      iconPath: 'assets/icons/status/issue.png',
    ),
    EunoraPermissionStatus.notConnected => const _PermissionStatusStyle(
      label: 'No conectado',
      background: Color(0xFFFFD6DE),
      color: Color(0xFFB45F71),
      iconPath: 'assets/icons/status/issue.png',
    ),
  };
}

class _Header extends StatelessWidget {
  const _Header({required this.onBack});

  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 22,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Transform.translate(
              offset: const Offset(-10, 0),
              child: IconButton(
                onPressed: onBack,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                icon: Image.asset(
                  'assets/icons/actions/back.png',
                  width: 22,
                  height: 22,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
          Text(
            'Eunora',
            style: EunoraTypography.cardTitleStyle.copyWith(
              color: EunoraOnboardingPermissionsPage.purple,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({
    required this.permission,
    required this.height,
    required this.background,
    required this.border,
    required this.title,
    required this.description,
    required this.status,
    required this.iconBackground,
    this.iconColor,
    required this.iconPath,
    required this.isBusy,
    required this.onPressed,
    this.realStatus = false,
  });

  final EunoraPermissionType permission;
  final bool realStatus;
  final double height;
  final Color background;
  final Color border;
  final String title;
  final String description;
  final EunoraPermissionStatus status;
  final Color iconBackground;
  final Color? iconColor;
  final String iconPath;
  final bool isBusy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final compact = height < 100;
    final statusStyle = _permissionStatusStyle(status);
    final unavailable = status == EunoraPermissionStatus.unavailable;
    final statusLabel =
        realStatus && status == EunoraPermissionStatus.notConnected
        ? 'No concedido'
        : statusStyle.label;
    final actionLabel = status == EunoraPermissionStatus.granted
        ? 'Cambiar'
        : unavailable
        ? 'No aplica'
        : realStatus
        ? 'Configurar'
        : 'Permitir';

    return Semantics(
      button: true,
      label: '$title. $statusLabel. $actionLabel permiso.',
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: border),
          borderRadius: BorderRadius.circular(18),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('permission-card-${permission.name}'),
          onTap: isBusy || unavailable ? null : onPressed,
          child: Container(
            constraints: BoxConstraints(minHeight: height),
            width: double.infinity,
            child: Padding(
              padding: realStatus
                  ? const EdgeInsets.fromLTRB(12, 7, 10, 7)
                  : const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Container(
                      width: realStatus ? 36 : 42,
                      height: realStatus ? 36 : 42,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: iconBackground,
                        shape: BoxShape.circle,
                      ),
                      child: Image.asset(
                        iconPath,
                        width: realStatus ? 24 : 28,
                        height: realStatus ? 24 : 28,
                        fit: BoxFit.contain,
                        color: iconColor,
                        colorBlendMode: iconColor == null
                            ? null
                            : BlendMode.srcIn,
                        filterQuality: FilterQuality.high,
                      ),
                    ),
                  ),
                  SizedBox(width: realStatus ? 10 : 14),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: EunoraTypography.bodyStyle.copyWith(
                            fontSize: compact
                                ? EunoraTypography.body
                                : EunoraTypography.body,
                            color: EunoraOnboardingPermissionsPage.title,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          description,
                          style: EunoraTypography.secondaryStyle.copyWith(
                            fontSize: compact
                                ? EunoraTypography.caption
                                : EunoraTypography.secondary,
                            color:
                                EunoraOnboardingPermissionsPage.cardSecondary,
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: _StatusPill(
                                  label: statusLabel,
                                  background: statusStyle.background,
                                  color: statusStyle.color,
                                  iconPath: statusStyle.iconPath,
                                  compact: compact,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: realStatus
                                    ? (compact ? 96 : 104)
                                    : (compact ? 68 : 80),
                              ),
                              child: Text(
                                isBusy ? 'Procesando…' : '$actionLabel ›',
                                key: Key(
                                  'permission-action-${permission.name}',
                                ),
                                maxLines: realStatus ? 2 : 1,
                                overflow: realStatus
                                    ? TextOverflow.visible
                                    : TextOverflow.ellipsis,
                                textAlign: TextAlign.right,
                                style: EunoraTypography.captionStyle.copyWith(
                                  color: EunoraOnboardingPermissionsPage.title,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.label,
    required this.background,
    required this.color,
    required this.iconPath,
    required this.compact,
  });

  final String label;
  final Color background;
  final Color color;
  final String iconPath;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(minHeight: compact ? 24 : 27),
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(
            iconPath,
            width: compact ? 17 : 20,
            height: compact ? 17 : 20,
            fit: BoxFit.contain,
            color: color,
            colorBlendMode: BlendMode.srcIn,
            filterQuality: FilterQuality.high,
          ),
          SizedBox(width: compact ? 4 : 5),
          Flexible(
            child: Text(
              label,
              style: EunoraTypography.captionStyle.copyWith(
                color: color,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PermissionNote extends StatelessWidget {
  const _PermissionNote({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('permissions-note'),
      constraints: BoxConstraints(minHeight: compact ? 76 : 94),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFE4E9F0)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 36,
            height: 36,
            child: Image.asset(
              '${EunoraOnboardingPermissionsPage.permissionsPath}/features/info.png',
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tú decides qué activar',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: EunoraTypography.cardTitleStyle.copyWith(
                    color: EunoraOnboardingPermissionsPage.title,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Puedes usar Eunora sin activarlos y cambiarlos después.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: EunoraTypography.captionStyle.copyWith(
                    color: EunoraOnboardingPermissionsPage.secondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
