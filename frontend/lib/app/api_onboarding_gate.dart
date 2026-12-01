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
  @override
  void initState() {
    super.initState();
    _pending = widget.settings.pendingOnboarding();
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
          child: Center(
            child: TextButton(
              onPressed: () => setState(() {
                _pending = widget.settings.pendingOnboarding();
              }),
              child: const Text(
                'No pudimos recuperar tus elecciones. Reintentar',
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
