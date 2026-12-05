part of '../profile.dart';

class EunoraAccountPage extends StatefulWidget {
  const EunoraAccountPage({
    super.key,
    this.onTabSelected,
    this.userStore,
    this.sessions,
    this.api,
  });

  final ValueChanged<int>? onTabSelected;
  final EunoraUserStore? userStore;
  final AnonymousSessions? sessions;
  final ApiClient? api;

  @override
  State<EunoraAccountPage> createState() => _EunoraAccountPageState();
}

class _EunoraAccountPageState extends State<EunoraAccountPage> {
  // Estado y datos derivados.
  late final EunoraUserStore _userStore;

  String get displayName => _userStore.displayName;
  bool get hasAccount => widget.api == null
      ? _userStore.hasAccount
      : widget.api!.sessions.accountEmail != null &&
            !widget.api!.sessions.canStartNew;
  bool _busy = false;
  String? _error;
  ({bool enabled, bool verified, bool viaGoogle})? _emailStatus;
  String? _emailStatusOwner;
  bool _emailStatusLoading = false;
  bool _emailStatusFailed = false;
  int _emailStatusGeneration = 0;

  // Ciclo de vida.
  @override
  void initState() {
    super.initState();
    _userStore = widget.userStore ?? EunoraUserStore.shared;
    _userStore.addListener(_handleUserChanged);
    widget.api?.sessions.addListener(_handleUserChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refreshEmailStatus();
    });
  }

  @override
  void dispose() {
    _userStore.removeListener(_handleUserChanged);
    widget.api?.sessions.removeListener(_handleUserChanged);
    super.dispose();
  }

  void _handleUserChanged() {
    if (!mounted) return;
    setState(() {});
    _refreshEmailStatus();
  }

  Future<void> _refreshEmailStatus({bool force = false}) async {
    final sessions = widget.api?.sessions;
    final owner = hasAccount ? sessions?.profileId : null;
    if (!mounted) return;
    if (!force && owner == _emailStatusOwner) return;
    final generation = ++_emailStatusGeneration;
    setState(() {
      _emailStatusOwner = owner;
      _emailStatus = null;
      _emailStatusFailed = false;
      _emailStatusLoading = owner != null;
    });
    if (owner == null || sessions == null) return;
    try {
      final status = await sessions.emailVerificationStatus();
      if (mounted &&
          generation == _emailStatusGeneration &&
          sessions.profileId == owner) {
        setState(() => _emailStatus = status);
      }
    } catch (_) {
      if (mounted && generation == _emailStatusGeneration) {
        setState(() => _emailStatusFailed = true);
      }
    } finally {
      if (mounted && generation == _emailStatusGeneration) {
        setState(() => _emailStatusLoading = false);
      }
    }
  }

  // Navegación y acciones del usuario.
  Future<void> _openSignIn({
    BuildContext? routeContext,
    bool replace = false,
  }) async {
    final navigationContext = routeContext ?? context;
    final api = widget.api;
    if (api != null &&
        !await confirmEunoraAccountSwitch(navigationContext, api.sessions)) {
      return;
    }
    if (!mounted || !navigationContext.mounted) return;
    final route = MaterialPageRoute<EunoraOnboardingAccountResult>(
      builder: (pageContext) => EunoraOnboardingSignInPage(
        onBack: () => Navigator.pop(pageContext),
        onLogin: api?.sessions.loginAccount,
        emailSessions: api?.sessions,
        onGoogleSignIn: api == null || !GoogleAccountService.isAvailable
            ? null
            : () => GoogleAccountService.signIn(api.sessions),
        onCreateAccount: () =>
            _openCreateAccount(routeContext: pageContext, replace: true),
        onFinished: (result) => Navigator.pop(pageContext, result),
      ),
    );
    final result = replace
        ? await Navigator.of(navigationContext).pushReplacement(route)
        : await Navigator.of(navigationContext).push(route);
    if (!mounted || result == null) return;
    _userStore.setHasAccount(api == null || api.sessions.accountEmail != null);
    if (api != null) {
      await _refreshName(api.sessions);
    } else if (result.mode == EunoraAccountMode.google) {
      final name = result.displayName?.trim();
      if (name != null && name.isNotEmpty) _userStore.setDisplayName(name);
    }
  }

  Future<void> _openCreateAccount({
    BuildContext? routeContext,
    bool replace = false,
  }) async {
    final api = widget.api;
    final route = MaterialPageRoute<EunoraOnboardingAccountResult>(
      builder: (pageContext) => EunoraOnboardingCreateAccountPage(
        initialDisplayName: _userStore.hasAccount
            ? null
            : _userStore.savedDisplayName,
        onBack: () => Navigator.pop(pageContext),
        onGoogleSignIn: api == null || !GoogleAccountService.isAvailable
            ? null
            : () => GoogleAccountService.signIn(
                api.sessions,
                linkCurrentProfile: true,
                localNickname: _userStore.hasAccount
                    ? null
                    : _userStore.savedDisplayName,
              ),
        emailSessions: api?.sessions,
        onRegister: api == null
            ? null
            : (name, email, password) async {
                await api.sessions.registerAccount(
                  email,
                  password,
                  displayName: name,
                );
              },
        onFinished: (result) => Navigator.pop(pageContext, result),
        onSignIn: () => _openSignIn(routeContext: pageContext, replace: true),
        onAnonymous: () => Navigator.pop(pageContext),
      ),
    );
    final result = replace
        ? await Navigator.of(routeContext ?? context).pushReplacement(route)
        : await Navigator.of(routeContext ?? context).push(route);
    if (!mounted || result == null) return;
    _userStore.setHasAccount(api == null || api.sessions.accountEmail != null);
    if (api != null) {
      await _refreshName(api.sessions);
    } else {
      final name = result.displayName?.trim();
      if (name != null && name.isNotEmpty) _userStore.setDisplayName(name);
    }
  }

  Future<void> _refreshName(AnonymousSessions sessions) async {
    try {
      await _userStore.refreshProfileName(sessions);
    } catch (_) {
      if (mounted) setState(() => _error = 'No pudimos recuperar el nombre.');
    }
  }

  Future<void> _editName() async {
    final controller = TextEditingController(
      text: _userStore.savedDisplayName ?? '',
    );

    final nextName = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Editar nombre'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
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

    if (nextName != null && nextName.isNotEmpty && mounted) {
      try {
        setState(() => _error = null);
        await _userStore.saveProfileName(
          nextName,
          widget.api?.sessions ?? widget.sessions,
        );
      } catch (error) {
        if (mounted) {
          setState(
            () => _error = error is ApiException
                ? error.message
                : 'No pudimos guardar el nombre. Reintenta.',
          );
        }
      }
    }
  }

  Future<void> _verifyEmail() async {
    final sessions = widget.api?.sessions;
    final email = sessions?.accountEmail;
    if (_busy || sessions == null || email == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final status = await sessions.emailVerificationStatus();
      if (!mounted) return;
      if (status.verified || !status.enabled) {
        await _refreshEmailStatus(force: true);
      } else {
        final owner = sessions.profileId!;
        final verified = await Navigator.of(context).push<bool>(
          MaterialPageRoute<bool>(
            builder: (_) => EunoraEmailCodePage(
              sessions: sessions,
              email: email,
              expectedProfileId: owner,
            ),
          ),
        );
        if (mounted && verified == true) {
          await _refreshEmailStatus(force: true);
          if (!mounted) return;
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Correo verificado.')));
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'No pudimos comprobar tu correo. Reintenta.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _closeAnonymousSession() async {
    final sessions = widget.api?.sessions;
    if (_busy || sessions == null || hasAccount) return;
    final owner = sessions.profileId;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Cerrar sesión sin cuenta?'),
        content: const Text(
          'Perderás el acceso a este perfil desde este teléfono. '
              'Como no tienes una cuenta vinculada, no podrás '
              'recuperarlo iniciando sesión.\n\n'
              'Cerrar sesión no borra los datos del servidor. '
              '\n\nSi quieres borrar tu perfil y sus datos, '
              'cancela y ve a Perfil > Datos y privacidad > '
              'Eliminar perfil y datos antes de cerrar sesión. \n\n'
              'Si comienzas otro perfil, tus datos anteriores '
              'no se trasladarán.\n\n'
              'Para conservar el acceso, cancela y crea una '
              'cuenta antes de cerrar.',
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

    if (confirmed != true ||
        !mounted ||
        _busy ||
        hasAccount ||
        sessions.profileId != owner) {
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await sessions.logoutAccount();
      _userStore.setHasAccount(false);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'No pudimos confirmar el cierre. Inténtalo nuevamente.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    if (_busy) return;
    final owner = widget.api?.sessions.profileId;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Cerrar sesión?'),
        content: const Text(
          'Podrás volver a entrar con tu cuenta. '
              'Cerrar sesión no elimina tu perfil ni sus datos.',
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

    if (confirmed != true ||
        !mounted ||
        _busy ||
        !hasAccount ||
        widget.api?.sessions.profileId != owner) {
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api?.sessions.logoutAccount();
      _userStore.setHasAccount(false);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ApiException
              ? error.message
              : 'No pudimos confirmar el cierre. Reintenta.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showAccountInfo() {
    _showMessage(
      context,
      '¿Qué cambia al crear una cuenta?',
      'Podrás recuperar los datos guardados en tu cuenta '
          'al iniciar sesión en otro dispositivo.\n\n'
          'Los títulos y notas que solo estén guardados en este '
          'teléfono no se trasladarán automáticamente.',
    );
  }


  // Composición visual de la página.
  @override
  Widget build(BuildContext context) =>
      widget.api == null && widget.sessions != null
      ? _AnonymousSessionPage(
          sessions: widget.sessions!,
          onTabSelected: widget.onTabSelected,
        )
      : EunoraProfileSubpage(
          title: 'Cuenta y acceso',
          subtitle: 'Tú eliges cómo usar Eunora.',
          onTabSelected: widget.onTabSelected,
          child: Column(
            children: [
              _AccountContent(
                displayName: displayName,
                hasAccount: hasAccount,
                onEditName: _editName,
                onCreateAccount: _openCreateAccount,
                onSignIn: _openSignIn,
                onSignOut: _busy ? null : _signOut,
                accountEmail: widget.api?.sessions.accountEmail,
                onShowAccountInfo: _showAccountInfo,
                emailVerifiedLabel: _emailStatus?.verified == true
                    ? (_emailStatus!.viaGoogle
                          ? 'Correo verificado mediante Google'
                          : 'Correo verificado')
                    : null,
                emailStatusLoading: _emailStatusLoading,
                onRetryEmailStatus: _emailStatusFailed
                    ? () => _refreshEmailStatus(force: true)
                    : null,
                onVerifyEmail:
                    widget.api != null &&
                        hasAccount &&
                        !_busy &&
                        _emailStatus?.enabled == true &&
                        _emailStatus?.verified == false
                    ? _verifyEmail
                    : null,
              ),
              if (_error != null) Text(_error!),
              if (widget.api != null && !hasAccount) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _closeAnonymousSession,
                  icon: const Icon(Icons.logout_rounded),
                  label: Text(_busy ? 'Cerrando sesión…' : 'Cerrar sesión'),
                ),
              ],
            ],
          ),
        );
}
