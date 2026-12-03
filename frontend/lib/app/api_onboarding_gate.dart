import 'package:flutter/material.dart';

import '../features/auth/widgets/auth_account_widgets.dart';

import '../core/api/api_client.dart';
import '../core/api/api_settings.dart';
import '../core/usage/usage_capture_controller.dart';
import '../features/profile/pages/api_settings_page.dart';

/// A committed session may still have unfinished onboarding after an interruption.
class ApiOnboardingGate extends StatefulWidget {
  const ApiOnboardingGate({
    super.key,
    required this.settings,
    required this.child,
    this.usageCapture,
  });
  final ApiSettings settings;
  final Widget child;
  final UsageCaptureController? usageCapture;

  @override
  State<ApiOnboardingGate> createState() => _ApiOnboardingGateState();
}

class _ApiOnboardingGateState extends State<ApiOnboardingGate> {
  late Future<Json?> _pending;
  Json? _review;

  Future<Json?> _recover() async {
    final draft = await widget.settings.pendingOnboarding();
    if (draft == null || draft['consent_choices'] == null) return draft;
    try {
      await widget.settings.finishPreparedOnboarding(draft);
      return null;
    } on OnboardingNoticeChanged {
      _review = {...draft}
        ..remove('consent_choices')
        ..remove('consents_confirmed');
      rethrow;
    } catch (error) {
      debugPrint(
        'Onboarding recovery failed: ${error.runtimeType}; HTTP ${error is ApiException ? error.status : null}',
      );
      rethrow;
    }
  }

  @override
  void initState() {
    super.initState();
    _pending = _recover();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Json?>(
    future: _pending,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const EunoraAccountBackdrop(
          child: Center(child: CircularProgressIndicator()),
        );
      }
      if (snapshot.hasError) {
        return EunoraAccountBackdrop(
          child: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _review == null
                          ? 'No pudimos terminar de guardar tus elecciones. Las conservamos para reintentar.'
                          : 'El aviso de privacidad cambió. Revisa tus decisiones antes de continuar.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => setState(() {
                        _pending = _review == null
                            ? _recover()
                            : Future.value(_review);
                        _review = null;
                      }),
                      child: Text(
                        _review == null ? 'Reintentar' : 'Revisar elecciones',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
      if (snapshot.data == null) return widget.child;
      return EunoraApiSettingsPage(
        settings: widget.settings,
        usageCapture: widget.usageCapture,
        onboarding: snapshot.data,
        onCompleted: () => setState(() {
          _pending = Future.value(null);
        }),
      );
    },
  );
}
