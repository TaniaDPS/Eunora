import 'package:eunora/core/usage/usage_capture_controller.dart';
import 'package:eunora/core/usage/usage_capture_widgets.dart';
import 'package:eunora/core/usage/usage_metric_uploader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_focus_sessions_test.dart' show FocusHarness, FocusServer;
import 'usage_capture_test.dart' show CaptureSettings, UsagePlatform;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final width in [320.0, 360.0]) {
    testWidgets(
      'diagnostics distinguish successful empty reads, ambiguity and lease at $width px',
      (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final h = FocusHarness(FocusServer());
        final platform = UsagePlatform();
        final controller = UsageCaptureController(
          settings: CaptureSettings(h.api),
          focus: h.sessions,
          platform: platform,
        );
        addTearDown(controller.dispose);
        controller.snapshot = {
          'state': 'capturing',
          'permission': 'granted',
          'windows': [
            {
              'categories': [
                {'duration_ms': 2000},
              ],
              'unobserved_ms': 4000,
              'excluded_ms': 3000,
              'idle_ms': 1000,
            },
          ],
          'last_read_success_ms': h.server.time.millisecondsSinceEpoch,
          'last_read_event_count': 0,
          'settled_through_ms': h.server.time.millisecondsSinceEpoch - 62000,
          'reconstruction_state': 'ambiguous',
          'active_candidate_count': 2,
          'ambiguity_since_ms': h.server.time.millisecondsSinceEpoch,
          'lease_confirmed_at_ms': h.server.time.millisecondsSinceEpoch,
          'lease_valid': true,
          'lease_remaining_ms': 75000,
          'late_closures_recovered': 1,
        };
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: UsageCapturePanel(controller: controller),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Última lectura exitosa de Android:'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Eventos relevantes en la última lectura: 0.'),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'Tiempo excluido de Eunora: 3 s. Tiempo inactivo o bloqueado: 1 s.',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('Sin cobertura dentro de las ventanas: 4 s.'),
          findsOneWidget,
        );
        expect(find.textContaining('Candidatos: 2.'), findsOneWidget);
        expect(
          find.textContaining('Estado reconstruido hasta:'),
          findsOneWidget,
        );
        expect(
          find.textContaining('75 s restantes de un máximo de 120 s.'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Cierres tardíos recuperados: 1.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        platform.state = 'confirmation_required';
        platform.diagnostics = {
          'last_read_success_ms': null,
          'last_read_event_count': 0,
          'read_failed': true,
          'lease_confirmed_at_ms': h.server.time.millisecondsSinceEpoch,
          'lease_valid': true, // A stale flag must not override suspension.
          'lease_remaining_ms': 0,
        };
        await controller.poll();
        await tester.pumpAndSettle();
        expect(
          find.text('Última lectura de Android: aún sin confirmar.'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Eventos relevantes en la última lectura:'),
          findsNothing,
        );
        expect(
          find.textContaining('La última lectura se interrumpió.'),
          findsOneWidget,
        );
        expect(
          find.text('Autorización temporal no vigente; no se consulta uso.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'capture information retains uploader errors and confirmation counts',
    (tester) async {
      final h = FocusHarness(FocusServer());
      final settings = CaptureSettings(h.api);
      final upload = UsageMetricUploader(
        settings: settings,
        focus: h.sessions,
        platform: UsagePlatform(),
      );
      upload.snapshot = {
        'state': 'conflict',
        'confirmed': 3,
        'pending': 2,
        'expired': 1,
      };
      upload.error = 'No se confirmó la misma métrica.';
      final controller = UsageCaptureController(
        settings: settings,
        focus: h.sessions,
        platform: UsagePlatform(),
        uploader: upload,
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: UsageCapturePanel(controller: controller),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'Envíos confirmados: 3. Pendientes: 2. Vencidos sin confirmar: 1.',
        ),
        findsOneWidget,
      );
      expect(find.text(upload.error!), findsOneWidget);
      expect(find.byKey(const Key('usage-upload-retry')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
