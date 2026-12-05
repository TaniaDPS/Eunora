import 'package:flutter/material.dart';

import '../../onboarding/pages/onboarding_accompaniment_page.dart';
import '../domain/intention_catalog.dart';
import '../domain/intention_repository.dart';

/// Reuses the onboarding intention selector; only loading and persistence
/// belong to this entry point. The existing suggestion frequency is untouched.
class EunoraMiIntencionPage extends StatefulWidget {
  const EunoraMiIntencionPage({super.key, required this.repository});

  final IntentionRepository repository;

  @override
  State<EunoraMiIntencionPage> createState() => _EunoraMiIntencionPageState();
}

class _EunoraMiIntencionPageState extends State<EunoraMiIntencionPage> {
  EunoraAccompanimentPreferences? _initial;
  bool _loading = true;
  bool _saving = false;
  bool _loadFailed = false;
  String? _error;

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
    if (_saving || selection == null) return;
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
