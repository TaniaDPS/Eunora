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

  // Ciclo de vida.
  @override
  void initState() {
    super.initState();
    _userStore = widget.userStore ?? EunoraUserStore.shared;
    _userStore.addListener(_handleUserChanged);
    widget.api?.sessions.addListener(_handleUserChanged);
  }

  @override
  void dispose() {
    _userStore.removeListener(_handleUserChanged);
    widget.api?.sessions.removeListener(_handleUserChanged);
    super.dispose();
  }

  void _handleUserChanged() {
    if (mounted) setState(() {});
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
  }

  Future<void> _openCreateAccount({
    BuildContext? routeContext,
    bool replace = false,
  }) async {
    final api = widget.api;
    final route = MaterialPageRoute<EunoraOnboardingAccountResult>(
      builder: (pageContext) => EunoraOnboardingCreateAccountPage(
        onBack: () => Navigator.pop(pageContext),
        onRegister: api == null
            ? null
            : (name, email, password) async {
                await api.sessions.registerAccount(email, password);
                _userStore.setDisplayName(name);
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
    final name = result.displayName?.trim();
    if (name != null && name.isNotEmpty) _userStore.setDisplayName(name);
  }

  Future<void> _editName() async {
    final controller = TextEditingController(text: displayName);

    final nextName = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Editar nombre'),
        content: TextField(controller: controller, autofocus: true),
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
      _userStore.setDisplayName(nextName);
    }
  }

  Future<void> _signOut() async {
    if (_busy) return;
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
      'Cuenta opcional',
      'Una cuenta permite respaldar y sincronizar tu progreso.',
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
              ),
              if (_error != null) Text(_error!),
              if (widget.api != null && !hasAccount)
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          _AnonymousSessionPage(sessions: widget.api!.sessions),
                    ),
                  ),
                  child: const Text('Administrar sesión anónima'),
                ),
            ],
          ),
        );
}
