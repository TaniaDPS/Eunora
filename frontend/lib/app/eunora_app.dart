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
import '../core/reminders/notification_settings_return.dart';

import 'dart:async';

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
  late final Future<Map<String, dynamic>?> _notificationReturn;
  bool _notificationReturnConsumed = false;
  bool _loadingNotificationReturn = false;
  int? _notificationReturnProfileRevision;
  bool _privacyInitialized = false;
  bool _deletionMode = false;
  bool _leavingDeletion = false;
  String? _deletionNavigationError;
  Timer? _deletionTimer;

  void _resetOnboardingChoices() {
    _dataChoices = {};
    _accompaniment = null;
    _onboardingIntentionId = null;
  }

  Widget _product({bool returnToPermissions = false}) {
    final base = EunoraShell(
      dependencies: dependencies,
      returnToPermissions: returnToPermissions,
      onNotificationReturnConsumed: () {
        _notificationReturnProfileRevision = null;
      },
    );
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
    _notificationReturn = NotificationSettingsReturn.take();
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
    _deletionTimer?.cancel();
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

    final privacy = dependencies.privacy;
    if (_deletionMode ||
        privacy?.busy == true ||
        privacy?.pending == true ||
        privacy?.receipt != null) {
      return;
    }

    setState(() {
      _sessionRevision++;
      _restoration = _restoreSession();
    });
  }

  void _privacyChanged() {
    if (!mounted) return;

    final privacy = dependencies.privacy;
    final active =
        privacy != null &&
        (privacy.busy ||
            privacy.pending ||
            privacy.receipt != null ||
            privacy.error != null);

    if (active) {
      _focusNotice?.stop().catchError((Object _) {});
    }

    setState(() {
      if (active != _deletionMode) {
        _deletionMode = active;
        _sessionRevision++;

        if (!active && _privacyInitialized) {
          _deletionNavigationError = null;
          _restoration = _restoreSession();
        }
      }
    });

    if (!active || privacy.busy || privacy.pending) {
      _deletionTimer?.cancel();
      _deletionTimer = null;
      return;
    }

    if (_privacyInitialized &&
        privacy.receipt != null &&
        !_leavingDeletion &&
        _deletionNavigationError == null) {
      _deletionTimer ??= Timer(
        const Duration(seconds: 3),
        _continueAfterDeletion,
      );
    }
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
    if (!_privacyInitialized) {
      try {
        final privacy = dependencies.privacy;
        await privacy?.restore();

        if (privacy != null) {
          if (privacy.pending && privacy.error == null) {
            await privacy.retryDeletion();
          }

          if (!privacy.pending && !privacy.busy && privacy.receipt != null) {
            await privacy.continueWithoutProfile();
          }
        }
      } finally {
        _privacyInitialized = true;
      }
    }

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
        if (dependencies.focusSessions!.hasPendingOrActiveJournal) return true;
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

  Future<void> _continueAfterDeletion() async {
    final privacy = dependencies.privacy;
    if (!mounted ||
        _leavingDeletion ||
        privacy == null ||
        privacy.busy ||
        privacy.pending ||
        privacy.receipt == null) {
      return;
    }

    _deletionTimer?.cancel();
    _deletionTimer = null;

    setState(() {
      _leavingDeletion = true;
      _deletionNavigationError = null;
    });

    try {
      await privacy.continueWithoutProfile();
    } catch (_) {
      if (mounted) {
        setState(() {
          _deletionNavigationError =
              'Tu perfil ya fue eliminado. No pudimos abrir '
              'el comienzo. Pulsa Continuar ahora para reintentar.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _leavingDeletion = false);
      }
    }
  }

  Widget _deletionStatus() {
    final privacy = dependencies.privacy!;
    final working = privacy.busy || _leavingDeletion;
    final completed =
        !privacy.pending && !privacy.busy && privacy.receipt != null;

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              'assets/images/backgrounds/03_botanical_background_profile.png',
              fit: BoxFit.cover,
            ),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (working)
                        const CircularProgressIndicator()
                      else
                        Icon(
                          completed
                              ? Icons.check_circle_outline
                              : Icons.info_outline,
                          size: 76,
                          color: EunoraTokens.brandTeal,
                        ),
                      const SizedBox(height: 24),
                      Text(
                        completed
                            ? 'Perfil eliminado'
                            : working
                            ? 'Eliminando tu perfil…'
                            : 'No pudimos confirmar el borrado',
                        textAlign: TextAlign.center,
                        style: EunoraTypography.bodyStyle.copyWith(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        completed
                            ? 'Tu perfil, su sesión y sus datos se '
                                  'eliminaron correctamente.\n\n'
                                  'Te llevaremos al comienzo.'
                            : working
                            ? 'Estamos comprobando el borrado y '
                                  'limpiando los datos de este teléfono.'
                            : 'No podemos asegurar que el proceso '
                                  'haya terminado. Comprueba tu conexión '
                                  'y vuelve a intentarlo.',
                        textAlign: TextAlign.center,
                        style: EunoraTypography.bodyStyle,
                      ),
                      if (_deletionNavigationError != null) ...[
                        const SizedBox(height: 16),
                        Text(
                          _deletionNavigationError!,
                          textAlign: TextAlign.center,
                        ),
                      ],
                      if (completed && !working) ...[
                        const SizedBox(height: 20),
                        if (_deletionNavigationError == null)
                          const Text('Continuando en unos segundos…'),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            key: const Key('continue-after-deletion'),
                            onPressed: _continueAfterDeletion,
                            child: const Text('Continuar ahora'),
                          ),
                        ),
                      ] else if (!working) ...[
                        const SizedBox(height: 24),
                        FilledButton(
                          key: const Key('retry-profile-deletion'),
                          onPressed: privacy.pending
                              ? privacy.retryDeletion
                              : privacy.deleteProfile,
                          child: const Text('Reintentar'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sessionHome() => FutureBuilder<bool>(
    future: _restoration,
    builder: (context, snapshot) {
      if (!_privacyInitialized &&
          snapshot.connectionState != ConnectionState.done) {
        return const EunoraAccountBackdrop(
          child: Center(child: CircularProgressIndicator()),
        );
      }
      final privacy = dependencies.privacy;
      if (privacy != null &&
          (_deletionMode ||
              privacy.busy ||
              privacy.pending ||
              privacy.receipt != null)) {
        return _deletionStatus();
      }
      if (dependencies.api!.sessions.closingAnonymousSession ||
          snapshot.connectionState != ConnectionState.done) {
        return const EunoraAccountBackdrop(
          child: Center(child: CircularProgressIndicator()),
        );
      }
      if (snapshot.hasError) {
        final error = snapshot.error;
        final connectionError =
            error is ApiException &&
            error is! SessionRecoveryException &&
            (error.status == null || (error.status ?? 0) >= 500);

        return EunoraAccountBackdrop(
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 32,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const CircleAvatar(
                        radius: 32,
                        backgroundColor: Color(0xFFDDF3ED),
                        child: Icon(
                          Icons.refresh_rounded,
                          size: 34,
                          color: Color(0xFF007D77),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        connectionError
                            ? 'No pudimos conectar con Eunora'
                            : 'No pudimos abrir tu sesión',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: const Color(0xFF193354),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        connectionError
                            ? 'Revisa tu conexión a internet y vuelve a intentarlo. '
                                  'Si el problema continúa, inténtalo más tarde.'
                            : 'Vuelve a intentarlo. Si sigues sin poder entrar '
                                  'y tienes una cuenta, puedes iniciar sesión nuevamente.',
                        textAlign: TextAlign.justify,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: const Color(0xFF667980),
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 28),
                      SizedBox(
                        height: 48,
                        child: FilledButton(
                          onPressed: _retry,
                          child: const Text('Reintentar'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: () =>
                            _openSignIn(context, confirmSwitch: false),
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
          ),
        );
      }
      return _homeWithNotificationReturn(snapshot.data == true);
    },
  );

  Widget _homeWithNotificationReturn(bool restored) {
    return FutureBuilder<Map<String, dynamic>?>(
      future: _notificationReturn,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const EunoraAccountBackdrop(
            child: Center(child: CircularProgressIndicator()),
          );
        }

        if (!_notificationReturnConsumed) {
          _notificationReturnConsumed = true;

          final entry = snapshot.data;
          final api = dependencies.api!;
          final owner = restored ? api.sessions.profileId : null;

          final matches =
              entry != null &&
              entry['base_url'] == api.transport.baseUrl &&
              entry['profile_id'] == owner;

          if (matches &&
              restored &&
              owner != null &&
              entry['target'] == 'profile') {
            _notificationReturnProfileRevision = _sessionRevision;
          } else if (matches && !restored && entry['target'] == 'onboarding') {
            final revision = _sessionRevision;
            _loadingNotificationReturn = true;

            WidgetsBinding.instance.addPostFrameCallback((_) {
              void finishLoading() {
                if (!mounted || !_loadingNotificationReturn) return;
                setState(() => _loadingNotificationReturn = false);
              }

              if (!mounted ||
                  !context.mounted ||
                  revision != _sessionRevision ||
                  api.sessions.profileId != null) {
                finishLoading();
                return;
              }

              _restoreNotificationOnboarding(entry);
              _openFeatures(context);
              final route = _openPermissions(context);

              final animation = route.animation;
              if (animation == null ||
                  animation.status == AnimationStatus.completed) {
                finishLoading();
              } else {
                animation.addStatusListener((status) {
                  if (status == AnimationStatus.completed) {
                    finishLoading();
                  }
                });
              }

              route.completed.then((_) => finishLoading());
            });
          }
        }

        return restored
            ? _product(
                returnToPermissions:
                    _notificationReturnProfileRevision == _sessionRevision,
              )
            : _loadingNotificationReturn
            ? const EunoraAccountBackdrop(
                child: Center(child: CircularProgressIndicator()),
              )
            : EunoraOnboardingWelcomePage(onFinished: _openFeatures);
      },
    );
  }

  void _restoreNotificationOnboarding(Map<String, dynamic> entry) {
    final choices = entry['choices'];
    _dataChoices = {
      for (final type in ApiSettings.onboardingConsentVersions.keys)
        type:
            choices is Map &&
            choices[type] == true &&
            (type != 'usage_metrics_processing' ||
                entry['usage_notice_version'] ==
                    ApiSettings.generalUsageNoticeVersion),
    };

    _notificationsPermissionRequested = true;

    final saved = entry['accompaniment'];
    if (saved is! Map) return;

    final frequencies = EunoraSuggestionFrequency.values.where(
      (value) => value.name == saved['frequency'],
    );
    final intentions = EunoraCareIntention.values.where(
      (value) => value.name == saved['intention'],
    );

    if (frequencies.isEmpty || intentions.isEmpty) return;

    _accompaniment = EunoraAccompanimentPreferences(
      frequency: frequencies.first,
      intention: intentions.first,
      emotionLoggingEnabled: saved['emotion'] == true,
      intentionTitle: saved['title'] is String
          ? saved['title'] as String
          : null,
    );

    _onboardingIntentionId = entry['intention_id'] is String
        ? entry['intention_id'] as String
        : null;
  }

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

  Future<void> _openSignIn(
    BuildContext context, {
    bool replace = false,
    bool confirmSwitch = true,
  }) async {
    final api = dependencies.api;
    if (confirmSwitch &&
        api != null &&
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
      if (status == EunoraPermissionStatus.granted) {
        final preferences = _accompaniment;

        await NotificationSettingsReturn.open(
          baseUrl: dependencies.api!.transport.baseUrl,
          target: 'onboarding',
          profileId: null,
          platform: const AndroidReminders(),
          draft: {
            'choices': Map<String, bool>.from(_dataChoices),
            'usage_notice_version': ApiSettings.generalUsageNoticeVersion,
            'intention_id': _onboardingIntentionId,
            if (preferences != null)
              'accompaniment': {
                'frequency': preferences.frequency.name,
                'intention': preferences.intention.name,
                'emotion': preferences.emotionLoggingEnabled,
                'title': preferences.intentionTitle,
              },
          },
        );
      } else if (_notificationsPermissionRequested) {
        await const AndroidReminders().openSettings();
      } else {
        _notificationsPermissionRequested = true;
        await const AndroidReminders().requestPermission();
      }
    }

    return null;
  }

  PageRoute<void> _openPermissions(BuildContext context) {
    final route = eunoraOnboardingRoute<void>(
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
    );

    Navigator.of(context).push<void>(route);
    return route;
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
