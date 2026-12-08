import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';

import '../../../core/api/api_client.dart';
import '../../../core/config/app_config.dart';

import '../../onboarding/pages/onboarding_accompaniment_page.dart';
import '../domain/intention_catalog.dart';
import '../domain/intention_repository.dart';

/// Reuses the onboarding intention selector; only loading and persistence
/// belong to this entry point. The existing suggestion frequency is untouched.
class EunoraMiIntencionPage extends StatefulWidget {
  const EunoraMiIntencionPage({
    super.key,
    required this.repository,
    this.requestApi,
    this.onRequested,
    this.syncExistingUsage,
    this.onDefenseDemo,
  });

  final IntentionRepository repository;
  final ApiClient? requestApi;
  final VoidCallback? onRequested;
  final Future<void> Function()? syncExistingUsage;
  final Future<void> Function(IntentionSelection)? onDefenseDemo;

  @override
  State<EunoraMiIntencionPage> createState() => _EunoraMiIntencionPageState();
}

class _EunoraMiIntencionPageState extends State<EunoraMiIntencionPage> {
  EunoraAccompanimentPreferences? _initial;
  bool _loading = true;
  bool _saving = false;
  bool _previewing = false;
  bool _loadFailed = false;
  String? _error;
  String? _requestKey, _requestId, _requestProfile;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final selection = await widget.repository.loadSelection();
      if (!mounted) return;
      final intention = EunoraCareIntention.values.firstWhere(
        (value) => value.categoryId == selection?.categoryId,
        orElse: () => EunoraCareIntention.appTime,
      );
      final area = findIntentionArea(intention.categoryId)!;
      setState(() {
        _initial = EunoraAccompanimentPreferences(
          frequency: EunoraSuggestionFrequency.balanced,
          intention: intention,
          emotionLoggingEnabled: false,
          intentionTitle: area.suggestions.contains(selection?.title)
              ? selection!.title
              : null,
        );
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  Future<void> _save(EunoraAccompanimentPreferences preferences) async {
    final selection = preferences.selection;
    if (_saving || _previewing || selection == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.saveSelection(selection);
      if (!mounted) return;
      final navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.pop(true);
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Intención elegida.')));
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'No pudimos elegir la intención.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _preview(IntentionSelection selection) async {
    final api = widget.requestApi;
    final key = intentionPresetKey(selection.categoryId, selection.title);
    if (AppConfig.defenseMode ||
        api == null ||
        key == null ||
        _previewing ||
        _saving) {
      return;
    }
    setState(() => _previewing = true);
    String? message;
    try {
      final profile = await api.sessions.localProfileId();
      if (profile == null || api.sessions.canStartNew) {
        throw const ApiException(401, 'Recupera tu sesión.');
      }
      if (_requestKey != key || _requestProfile != profile) {
        _requestId = null;
      }
      _requestKey = key;
      _requestProfile = profile;
      _requestId ??= newClientId();
      final requestId = _requestId!;
      Future<Json> submit() async {
        return await api.request(
          'POST',
          'interventions/requested',
          body: {'client_request_id': requestId, 'statement_key': key},
          expectedProfileId: profile,
        ) as Json;
      }

      try {
        await submit();
      } on ApiException catch (failure) {
        final sync = widget.syncExistingUsage;
        if (failure.code != 'no_available_usage_metric' || sync == null) {
          rethrow;
        }
        if (!mounted || await api.sessions.localProfileId() != profile) {
          rethrow;
        }
        // Only flush existing eligible windows through the existing uploader.
        // Do not change consent, Android permissions or capture configuration.
        await sync();
        if (!mounted || await api.sessions.localProfileId() != profile) {
          rethrow;
        }
        await submit();
      }
      _requestId = null;
      // Only reconcile native notices. Navigation is handled by takeOpen
      // after the user taps the Android notification.
      if (mounted &&
          await api.sessions.localProfileId() == profile &&
          mounted) {
        widget.onRequested?.call();
      }
    } on ApiException catch (e) {
      if (kDebugMode) {
        debugPrint('[EunoraRequested] HTTP ${e.status}; code=${e.code}');
      }
      if (e.code == 'no_available_usage_metric') {
        message = 'Usa alguna aplicación unos minutos y vuelve a intentarlo cuando Eunora haya registrado tu uso.';
      } else if (e.code == 'usage_metrics_consent_required') {
        message =
            'No hay autorización de uso activa para registrar esta sugerencia.';
      } else if (e.status == 401 || e is SessionRecoveryException) {
        message = 'No pudimos confirmar tu sesión. Vuelve a iniciar sesión.';
      } else if (e.status == 429) {
        message = 'Has solicitado varias sugerencias. Inténtalo más tarde.';
      } else if (e.status == 404 || e.status == 405) {
        message = 'Esta versión del servidor no admite solicitar sugerencias.';
      } else if (e.status == null) {
        message = 'No pudimos conectar con Eunora. Revisa tu conexión e inténtalo nuevamente.';
      } else {
        message =
            'No pudimos confirmar la sugerencia (${e.status}). Inténtalo nuevamente.';
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[EunoraRequested] error=${error.runtimeType}');
      }
      message = 'No pudimos confirmar la sugerencia. Inténtalo nuevamente.';
    } finally {
      if (mounted) {
        setState(() => _previewing = false);
        if (message != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
        }
      }
    }
  }

  /// An explicit local demo, never a fallback from a server request.
  Future<void> _demonstrate(IntentionSelection selection) async {
    final demo = widget.onDefenseDemo;
    if (!AppConfig.defenseMode ||
        demo == null ||
        _previewing ||
        _saving ||
        intentionPresetKey(selection.categoryId, selection.title) == null) {
      return;
    }
    setState(() => _previewing = true);
    try {
      await demo(selection);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No pudimos crear la demostración. Inténtalo nuevamente.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _previewing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _loadFailed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Mi intención')),
        body: Center(
          child: _loading
              ? const CircularProgressIndicator(
                  color: EunoraOnboardingAccompanimentPage.purple,
                )
              : TextButton(
                  onPressed: _load,
                  child: const Text(
                    'No pudimos recuperar tu intención. Reintentar',
                  ),
                ),
        ),
      );
    }
    return EunoraOnboardingAccompanimentPage(
      initialPreferences: _initial,
      intentionOnly: true,
      intentionSaving: _saving,
      onPreviewIntention: !AppConfig.defenseMode && widget.requestApi != null
          ? _preview
          : null,
      onDemoIntention: AppConfig.defenseMode && widget.onDefenseDemo != null
          ? _demonstrate
          : null,
      previewBusy: _previewing,
      intentionError: _error,
      showEmotionLogging: false,
      onBack: () => Navigator.of(context).maybePop(),
      onPreferencesChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
      onFinished: (_, preferences) => _save(preferences),
    );
  }
}
