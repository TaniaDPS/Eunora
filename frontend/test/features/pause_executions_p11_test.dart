import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/features/pause/pages/pause_catalog_page.dart';
import 'package:eunora/features/pause/pages/pause_breathing_page.dart';
import 'package:eunora/features/pause/pages/pause_mental_dump_page.dart';
import 'package:eunora/features/pause/widgets/pause_recording.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api_pause_executions_p11_test.dart' show PauseHarness;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'a large history never expands or adds history requests to the botanical catalog',
    (tester) async {
      final h = PauseHarness();
      await h.connect();
      for (var i = 0; i < 25; i++) {
        h.server.rows['old-$i'] = {
          'id': 'old-$i',
          'exercise_id': 'walk',
          'status': 'completed',
          'effective_seconds': 60,
          'started_at': h.server.time.toIso8601String(),
        };
      }
      await tester.pumpWidget(
        MaterialApp(home: EunoraPauseCatalogPage(api: h.pauses)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Historial de pausas'), findsNothing);
      expect(find.text('Cargar más pausas'), findsNothing);
      expect(find.byType(ListTile), findsNothing);
      expect(
        h.server.requests.where(
          (r) =>
              r.method == 'GET' && r.url.path.endsWith('/exercise-executions'),
        ),
        isEmpty,
      );
      expect(h.server.rows.length, 25);
      expect(tester.takeException(), isNull);
    },
  );

  Future<PauseHarness> open(WidgetTester tester, {bool mental = false}) async {
    tester.view.physicalSize = const Size(1080, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final h = PauseHarness();
    await h.connect();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => RecordedPausePage(
                    api: h.pauses,
                    exerciseId: mental ? 'mentalDump' : 'breathing',
                    startOnOpen: mental,
                    child: mental
                        ? const EunoraPauseMentalDumpPage()
                        : const EunoraPauseBreathingPage(),
                  ),
                ),
              ),
              child: const Text('Abrir pausa'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir pausa'));
    await tester.pumpAndSettle();
    expect(find.text('Entendido'), findsOneWidget);
    await tester.tap(find.text('Entendido'));
    await tester.pumpAndSettle();
    return h;
  }

  testWidgets(
    'start is not completion; lost finish offers retry and confirms only once',
    (tester) async {
      final h = await open(tester);
      expect(h.server.rows, isEmpty);
      await tester.tap(find.text('Iniciar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(h.server.rows.values.single['status'], 'active');
      h.server.loseFinish = true;
      await tester.ensureVisible(find.text('Terminar antes'));
      await tester.tap(find.text('Terminar antes'));
      await tester.pumpAndSettle();
      expect(find.text('Pausa guardada.'), findsNothing);
      expect(find.text('Reintentar sincronización'), findsOneWidget);
      expect(await h.pauses.pending(), isNotNull);
      await tester.tap(find.text('Reintentar sincronización'));
      await tester.pumpAndSettle();
      expect(await h.pauses.pending(), isNull);
      expect(
        h.server.rows.values.where((r) => r['status'] == 'abandoned').length,
        1,
      );
      final patches = h.server.requests
          .where((r) => r.method == 'PATCH')
          .toList();
      expect(patches[0].body, patches[1].body);
      expect(find.text('Abrir pausa'), findsOneWidget);
    },
  );

  testWidgets(
    'back during an active pause records abandonment instead of completion',
    (tester) async {
      final h = await open(tester);
      await tester.tap(find.text('Iniciar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(h.server.rows.values.single['status'], 'abandoned');
      expect(await h.pauses.pending(), isNull);
    },
  );

  testWidgets(
    'mental dump saves only locally and completes a text-free execution',
    (tester) async {
      final h = await open(tester, mental: true);
      expect(h.server.rows.values.single['status'], 'active');
      await tester.enterText(find.byType(TextField), 'PRIVATE REFLECTION');
      final save = find.text('Guardar para después');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('Pausa terminada'), findsOneWidget);
      await tester.tap(find.text('Sí'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar y salir'));
      await tester.pumpAndSettle();
      expect(h.server.rows.values.single['result'], {
        'perceived_helpfulness': 5,
      });
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(await h.pauses.privateDraftKey()),
        'PRIVATE REFLECTION',
      );
      expect(h.server.rows.values.single['status'], 'completed');
      for (final request in h.server.requests.where(
        (r) => r.method == 'PATCH',
      )) {
        expect(jsonDecode(request.body), isNot(contains('note')));
        expect(request.body, isNot(contains('PRIVATE REFLECTION')));
      }
    },
  );

  testWidgets('help preserves the draft and skipping records completion once', (
    tester,
  ) async {
    final h = await open(tester, mental: true);
    await tester.enterText(find.byType(TextField), 'Un momento');
    await tester.tap(find.byTooltip('Ayuda de la pausa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entendido'));
    await tester.pumpAndSettle();
    expect(find.text('Un momento'), findsOneWidget);
    final done = find.text('Terminar y borrar');
    await tester.ensureVisible(done);
    await tester.tap(done);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Omitir y salir'));
    await tester.pumpAndSettle();
    expect(h.server.rows.values.single['status'], 'completed');
    expect(h.server.rows.values.single['result'], isNull);
    expect(h.server.requests.where((r) => r.method == 'PATCH'), hasLength(1));
    await tester.tap(find.text('Abrir pausa'));
    await tester.pumpAndSettle();
    expect(find.text('Entendido'), findsNothing);
    expect(find.byTooltip('Ayuda de la pausa'), findsOneWidget);
  });
  testWidgets(
    'restart recovers an immutable finish without adding history to the catalog',
    (tester) async {
      final h = PauseHarness();
      await h.connect();
      await h.pauses.start('walk');
      h.server.loseFinish = true;
      await expectLater(
        h.pauses.finish(completed: true, effectiveSeconds: 0),
        throwsA(isA<ApiException>()),
      );
      h.restartRecorder();
      await tester.pumpWidget(
        MaterialApp(home: EunoraPauseCatalogPage(api: h.pauses)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Recuperar pausa pendiente'), findsNothing);
      expect(await h.pauses.pending(), isNull);
      expect(find.text('Historial de pausas'), findsNothing);
      expect(find.text('Completada · 0 s'), findsNothing);
      expect((await h.pauses.history()).single['status'], 'completed');
      expect(h.server.rows.length, 1);
    },
  );

  testWidgets('unfinished pause after restart closes with unknown duration', (
    tester,
  ) async {
    final h = PauseHarness();
    await h.connect();
    await h.pauses.start('walk');
    h.restartRecorder();
    await tester.pumpWidget(
      MaterialApp(home: EunoraPauseCatalogPage(api: h.pauses)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cerrar pausa pendiente como abandonada'), findsNothing);
    expect(await h.pauses.pending(), isNull);
    expect(h.server.rows.values.single['status'], 'abandoned');
    expect(h.server.rows.values.single['effective_seconds'], isNull);
    expect(find.text('Historial de pausas'), findsNothing);
    expect(find.text('Abandonada · Duración desconocida'), findsNothing);
    expect((await h.pauses.history()).single['status'], 'abandoned');
  });

  testWidgets('an old activity cannot finish a new profile pause', (
    tester,
  ) async {
    final h = await open(tester);
    await tester.tap(find.text('Iniciar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await h.api.sessions.forgetDeletedProfile();
    h.server.profile = 'other-profile';
    await h.connect();
    await h.pauses.start('walk');
    await tester.ensureVisible(find.text('Terminar antes'));
    await tester.tap(find.text('Terminar antes'));
    await tester.pumpAndSettle();
    expect(h.server.requests.where((r) => r.method == 'PATCH'), isEmpty);
    expect(
      h.server.rows.values.every((row) => row['status'] == 'active'),
      isTrue,
    );
  });
}
