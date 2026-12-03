import 'package:flutter/material.dart';

import '../core/theme/eunora_tokens.dart';
import '../core/api/api_client.dart';
import '../core/reminders/focus_system_notice.dart';
import '../core/reminders/android_reminders.dart';
import '../core/api/api_settings.dart';
import '../core/config/app_config.dart';
import '../core/usage/usage_capture_widgets.dart';
import '../core/usage/android_usage_capture.dart';
import '../features/auth/auth.dart';
import '../features/onboarding/onboarding.dart';
import '../features/intentions/domain/intention_catalog.dart';
import 'app_dependencies.dart';
import 'eunora_shell.dart';
import 'api_onboarding_gate.dart';
import '../core/theme/eunora_typography.dart';
import '../features/profile/pages/profile_data_page.dart';

class EunoraApp extends StatefulWidget {
  const EunoraApp({
    super.key,
    required this.dependencies,
    this.showOnboarding = false,
  });

  final AppDependencies dependencies;
  final bool showOnboarding;

  @override
  State<EunoraApp> createState() => _EunoraAppState();
}

class _EunoraAppState extends State<EunoraApp> with WidgetsBindingObserver {
  AppDependencies get dependencies => widget.dependencies;
  Future<bool>? _restoration;
  int _sessionRevision = 0;
  FocusSystemNotice? _focusNotice;
  EunoraAccompanimentPreferences? _accompaniment;
  String? _onboardingIntentionId;
  Map<String, bool> _dataChoices = {};
  bool _notificationsPermissionRequested = false;

  void _resetOnboardingChoices() {
    _dataChoices = {};
    _accompaniment = null;
    _onboardingIntentionId = null;
  }

  Widget _product() {
    final base = EunoraShell(dependencies: dependencies);
    final capture = dependencies.usageCapture;
    final shell = capture == null
        ? base
        : UsageCaptureGate(controller: capture, child: base);
    return dependencies.api == null
        ? shell
        : ApiOnboardingGate(
            settings: ApiSettings(dependencies.api!),
            usageCapture: capture,
            child: shell,
          );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    dependencies.reminders?.foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    dependencies.reminders?.attach();
    if (dependencies.focusSessions != null) {
      _focusNotice = FocusSystemNotice(dependencies.focusSessions!)..attach();
    }
    _restoration = dependencies.api == null ? null : _restoreSession();
    dependencies.api?.sessions.addListener(_sessionChanged);
    dependencies.privacy?.addListener(_privacyChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    dependencies.reminders?.detach();
    _focusNotice?.detach();
    dependencies.api?.operations?.lifecycle(false);
    dependencies.api?.sessions.removeListener(_sessionChanged);
    dependencies.privacy?.removeListener(_privacyChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    dependencies.reminders?.lifecycle(foreground);
    dependencies.api?.operations?.lifecycle(foreground);
    if (foreground) _focusNotice?.changed();
  }

  void _sessionChanged() {
    if (!mounted) return;
    setState(() {
      _sessionRevision++;
      _restoration = _restoreSession();
    });
  }

  void _privacyChanged() {
    if (dependencies.privacy?.pending == true) {
      _focusNotice?.stop().catchError((Object _) {});
    }
    if (mounted) setState(() {});
  }

  void _retry() => setState(() {
    _restoration = _restoreSession();
  });

  Future<bool> _restoreSession() {
    final result = _restoreWithLocalFocus();
    // Notifications may precede the FutureBuilder frame; its error still propagates.
    result.ignore();
    return result;
  }

  Future<bool> _restoreWithLocalFocus() async {
    await dependencies.privacy?.restore();
    if (dependencies.privacy?.pending == true ||
        dependencies.privacy?.receipt != null) {
      return false;
    }
    try {
      final restored = await dependencies.api!.sessions.restore();
      if (!restored) {
        _resetOnboardingChoices();
        dependencies.userStore.resetForFreshSession();
      } else {
        try {
          await dependencies.userStore.refreshProfileName(
            dependencies.api!.sessions,
          );
        } on ApiException catch (error) {
          if (error.status == 401) rethrow;
          // A failed name refresh must not block an otherwise usable session.
        }
      }
      dependencies.userStore.setHasAccount(
        dependencies.api!.sessions.accountEmail != null,
      );
      dependencies.api?.operations?.lifecycle(
        WidgetsBinding.instance.lifecycleState == null ||
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      );
      return restored;
    } on ApiException catch (e) {
      // A saved focus may be used locally while the network is unavailable.
      // Authentication failures still use the existing recovery screen.
      if (e is! SessionRecoveryException &&
          (e.status == null || e.status! >= 500 || e.status == 429) &&
          dependencies.focusSessions != null) {
        await dependencies.focusSessions!.restore();
        if (dependencies.focusSessions!.recoverable) return true;
      }
      rethrow;
    }
  }

  Future<void> _startNew(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Comenzar con otro perfil?'),
        content: const Text(
          'Se descartará la credencial de este dispositivo. Los datos del perfil anterior no se borrarán del servidor y no podrás recuperarlos sin otra credencial. Los títulos y notas locales no se transfieren al nuevo perfil.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Comenzar otro perfil'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await dependencies.api!.sessions.startNew();
      await ApiSettings(dependencies.api!).completeOnboarding();
      _resetOnboardingChoices();
      if (mounted) _sessionChanged();
    } catch (_) {
      if (mounted) _retry();
    }
  }

  Widget _sessionHome() => FutureBuilder<bool>(
    future: _restoration,
    builder: (context, snapshot) {
      if (dependencies.privacy?.pending == true ||
          dependencies.privacy?.receipt != null) {
        return EunoraProfileDataPage(privacy: dependencies.privacy!);
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return const EunoraAccountBackdrop(
          child: Center(child: CircularProgressIndicator()),
        );
      }
      if (snapshot.hasError) {
        final error = snapshot.error;
        return EunoraAccountBackdrop(
          child: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'No pudimos recuperar tu sesión',
                      style: TextStyle(fontSize: 22),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      error is ApiException ? error.message : 'No pudimos acceder a la sesión guardada. Conservamos la credencial para que puedas reintentar.',
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _retry,
                      child: const Text('Reintentar'),
                    ),
                    TextButton(
                      onPressed: () => _openSignIn(context),
                      child: const Text('Volver a iniciar sesión'),
                    ),
                    if (dependencies.api!.sessions.canStartNew)
                      TextButton(
                        onPressed: () => _startNew(context),
                        child: const Text('Comenzar otro perfil'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
      return snapshot.data == true
          ? _product()
          : EunoraOnboardingWelcomePage(onFinished: _openFeatures);
    },
  );

  Future<void> _finishOnboarding(
    BuildContext context,
    EunoraOnboardingAccountResult result,
  ) async {
    final selection = _accompaniment?.selection;
    if (dependencies.api == null && selection != null) {
      await dependencies.intentionRepository.saveSelection(selection);
      if (!context.mounted) return;
    }
    final name = result.displayName?.trim();
    if ((dependencies.api == null ||
            result.mode == EunoraAccountMode.anonymous) &&
        name != null &&
        name.isNotEmpty) {
      dependencies.userStore.setDisplayName(name);
    }
    dependencies.userStore.setHasAccount(
      dependencies.api != null
          ? dependencies.api!.sessions.accountEmail != null
          : result.mode != EunoraAccountMode.anonymous,
    );
    _resetOnboardingChoices();
    Navigator.of(context).pushAndRemoveUntil(
      eunoraOnboardingRoute(builder: (_) => _product()),
      (route) => false,
    );
  }

  Future<void> _prepareAccountOnboarding({String? attempt}) async {
    final api = dependencies.api!;
    final owner = await api.sessions.localProfileId();
    if (owner == null && attempt == null) {
      throw const SessionRecoveryException('No pudimos confirmar el perfil.');
    }
    final choice = _accompaniment;
    // Recovery sign-in or a linked profile without a first-use journey must
    // keep the server's existing choices.
    if (choice == null) return;
    final selection = choice.selection;
    final key = selection == null
        ? null
        : intentionPresetKey(selection.categoryId, selection.title);
    if (selection != null && key == null) {
      throw StateError('Elige una intención válida.');
    }
    await ApiSettings(api).prepareOnboarding({
      'profile_id': ?owner,
      'onboarding_attempt': ?attempt,
      'consent_choices': {
        for (final entry in ApiSettings.onboardingConsentVersions.entries)
          entry.key: {
            'granted': _dataChoices[entry.key] == true,
            'notice_version': entry.value,
            if (_dataChoices[entry.key] == true)
              'client_event_id': newClientId(),
          },
      },
      'frequency': choice.frequency.name,
      'improvement_areas': [
        switch (choice.intention) {
          EunoraCareIntention.appTime => 'social_media_relationship',
          EunoraCareIntention.sleep => 'rest',
          EunoraCareIntention.emotions => 'wellbeing',
          _ => 'focus',
        },
      ],
      'time_zone': AppConfig.timeZone,
      if (selection != null)
        'guiding_intention': {
          'category': selection.categoryId,
          'statement_key': key,
          'client_id': _onboardingIntentionId ??= newClientId(),
        },
    });
  }

  Future<EunoraOnboardingAccountResult?> _googleOnboarding({
    bool linkCurrentProfile = false,
    String? localNickname,
  }) async {
    final sessions = dependencies.api!.sessions;
    final previous = await sessions.localProfileId();
    return GoogleAccountService.signIn(
      sessions,
      linkCurrentProfile: linkCurrentProfile,
      localNickname: localNickname,
      onCreated: () async {
        if (await sessions.localProfileId() != previous) {
          await _prepareAccountOnboarding();
          // Google confirms the credential before invoking onCreated. Re-read
          // the gate after the draft is durable, even if restoration began earlier.
          if (mounted) _sessionChanged();
        }
      },
    );
  }

  Future<void> _openSignIn(BuildContext context, {bool replace = false}) async {
    final api = dependencies.api;
    if (api != null &&
        !await confirmEunoraAccountSwitch(context, api.sessions)) {
      return;
    }
    if (!context.mounted) return;
    final route = eunoraOnboardingRoute<void>(
      builder: (pageContext) => EunoraOnboardingSignInPage(
        onBack: () => Navigator.of(pageContext).pop(),
        onLogin: api?.sessions.loginAccount,
        emailSessions: api?.sessions,
        onGoogleSignIn: api == null || !GoogleAccountService.isAvailable
            ? null
            : () => _googleOnboarding(),
        onCreateAccount: () => _openCreateAccount(pageContext, replace: true),
        onFinished: (result) => _finishOnboarding(pageContext, result),
      ),
    );
    if (replace) {
      Navigator.of(context).pushReplacement(route);
    } else {
      Navigator.of(context).push(route);
    }
  }

  void _openAnonymousProfile(BuildContext context, {bool replace = false}) {
    final route = eunoraOnboardingRoute<void>(
      builder: (pageContext) => EunoraOnboardingAnonymousProfilePage(
        onConnectWithName: dependencies.api == null
            ? null
            : (name) async {
                final sessions = dependencies.api!.sessions;
                final attempt = await sessions.stageNewProfileOnboarding();
                if (attempt != null) {
                  await _prepareAccountOnboarding(attempt: attempt);
                }
                await sessions.connect();
                dependencies.userStore.setDisplayName(name);
              },
        onBack: () => Navigator.of(pageContext).pop(),
        onFinished: (result) => _finishOnboarding(pageContext, result),
      ),
    );
    if (replace) {
      Navigator.of(context).pushReplacement(route);
    } else {
      Navigator.of(context).push(route);
    }
  }

  void _openCreateAccount(BuildContext context, {bool replace = false}) {
    final api = dependencies.api;
    final route = eunoraOnboardingRoute<void>(
      builder: (pageContext) => EunoraOnboardingCreateAccountPage(
        initialDisplayName: dependencies.userStore.hasAccount
            ? null
            : dependencies.userStore.savedDisplayName,
        onBack: () => Navigator.of(pageContext).pop(),
        onGoogleSignIn: api == null || !GoogleAccountService.isAvailable
            ? null
            : () => _googleOnboarding(
                linkCurrentProfile: true,
                localNickname: dependencies.userStore.hasAccount
                    ? null
                    : dependencies.userStore.savedDisplayName,
              ),
        emailSessions: api?.sessions,
        beforeEmailVerification: api == null
            ? null
            : () async {
                final attempt = await api.sessions.stageNewProfileOnboarding();
                if (attempt != null) {
                  await _prepareAccountOnboarding(attempt: attempt);
                }
              },
        onRegister: api == null
            ? null
            : (name, email, password) async {
                final attempt = await api.sessions.stageNewProfileOnboarding();
                if (attempt != null) {
                  await _prepareAccountOnboarding(attempt: attempt);
                }
                await api.sessions.registerAccount(
                  email,
                  password,
                  displayName: name,
                );
              },
        onFinished: (result) => _finishOnboarding(pageContext, result),
        onSignIn: () => _openSignIn(pageContext, replace: true),
        onAnonymous: () => _openAnonymousProfile(pageContext, replace: true),
      ),
    );
    if (replace) {
      Navigator.of(context).pushReplacement(route);
    } else {
      Navigator.of(context).push(route);
    }
  }

  void _openAccountChoice(BuildContext context) {
    Navigator.of(context).push(
      eunoraOnboardingRoute<void>(
        builder: (pageContext) => EunoraOnboardingAccountChoicePage(
          onBack: () => Navigator.of(pageContext).pop(),
          onCreateAccount: () => _openCreateAccount(pageContext),
          onSignIn: () => _openSignIn(pageContext),
          onContinueWithoutAccount: () => _openAnonymousProfile(pageContext),
        ),
      ),
    );
  }

  void _openAccompaniment(BuildContext context) {
    Navigator.of(context).push(
      eunoraOnboardingRoute<void>(
        builder: (pageContext) => EunoraOnboardingAccompanimentPage(
          showEmotionLogging: dependencies.api == null,
          initialPreferences: _accompaniment,
          onPreferencesChanged: (preferences) => _accompaniment = preferences,
          onBack: () => Navigator.of(pageContext).pop(),
          onFinished: (pageContext, preferences) {
            _accompaniment = preferences;
            _onboardingIntentionId = newClientId();
            _openAccountChoice(pageContext);
          },
        ),
      ),
    );
  }

  Future<Map<EunoraPermissionType, EunoraPermissionStatus>>
  _devicePermissions() async {
    final states = await Future.wait([
      const AndroidUsageCapture().status().catchError(
        (Object _) => <String, dynamic>{},
      ),
      const AndroidReminders().status().catchError(
        (Object _) => <String, dynamic>{},
      ),
    ]);
    EunoraPermissionStatus status(Object? value) => switch (value) {
      'granted' => EunoraPermissionStatus.granted,
      'unsupported' => EunoraPermissionStatus.unavailable,
      'denied' => EunoraPermissionStatus.notConnected,
      _ => EunoraPermissionStatus.pending,
    };
    return {
      EunoraPermissionType.appUsage: status(states[0]['permission']),
      EunoraPermissionType.notifications: status(states[1]['permission']),
    };
  }

  Future<EunoraPermissionStatus?> _requestDevicePermission(
    EunoraPermissionType permission,
    EunoraPermissionStatus status,
  ) async {
    if (permission == EunoraPermissionType.appUsage) {
      await const AndroidUsageCapture().openSettings();
    } else if (permission == EunoraPermissionType.notifications) {
      if (status == EunoraPermissionStatus.granted ||
          _notificationsPermissionRequested) {
        await const AndroidReminders().openSettings();
      } else {
        _notificationsPermissionRequested = true;
        await const AndroidReminders().requestPermission();
      }
    }
    return null; // The page rereads both native permissions after the request.
  }

  void _openPermissions(BuildContext context) {
    Navigator.of(context).push(
      eunoraOnboardingRoute<void>(
        builder: (pageContext) => EunoraOnboardingPermissionsPage(
          onBack: () => Navigator.of(pageContext).pop(),
          onFinished: _openAccompaniment,
          loadStatuses: dependencies.api == null ? null : _devicePermissions,
          onPermissionRequested: dependencies.api == null
              ? null
              : _requestDevicePermission,
          showCalendar: false,
          showDataChoices: dependencies.api != null,
          initialDataChoices: _dataChoices,
          onDataChoicesChanged: (choices) => _dataChoices = choices,
        ),
      ),
    );
  }

  void _openFeatures(BuildContext context) {
    Navigator.of(context).push(
      eunoraOnboardingRoute<void>(
        builder: (pageContext) => EunoraOnboardingFeaturesPage(
          onBack: () => Navigator.of(pageContext).pop(),
          onFinished: _openPermissions,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      key: ValueKey(_sessionRevision),
      title: 'Eunora',
      debugShowCheckedModeBanner: false,

      theme: ThemeData(
        useMaterial3: true,
        fontFamily: EunoraTypography.fontFamily,
        scaffoldBackgroundColor: const Color(0xFFF7FAF9),

        colorScheme: ColorScheme.fromSeed(
          seedColor: EunoraTokens.brandTeal,
          surface: EunoraTokens.surface,
        ),

        textTheme: const TextTheme(
          headlineSmall: EunoraTypography.pageTitleStyle,
          titleLarge: EunoraTypography.sectionTitleStyle,
          titleMedium: EunoraTypography.cardTitleStyle,
          bodyLarge: EunoraTypography.bodyStyle,
          bodyMedium: EunoraTypography.secondaryStyle,
          bodySmall: EunoraTypography.captionStyle,
          labelLarge: EunoraTypography.cardTitleStyle,
          labelMedium: EunoraTypography.secondaryStyle,
          labelSmall: EunoraTypography.captionStyle,
        ),
      ),

      home: dependencies.api != null
          ? _sessionHome()
          : widget.showOnboarding
          ? EunoraOnboardingWelcomePage(onFinished: _openFeatures)
          : EunoraShell(dependencies: dependencies),
    );
  }
}
