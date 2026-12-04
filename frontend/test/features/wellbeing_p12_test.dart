import 'package:eunora/features/wellbeing/data/mood_energy_store.dart';
import 'package:eunora/features/wellbeing/pages/wellbeing_history_page.dart';
import 'package:eunora/features/wellbeing/pages/registrar_animo_energia_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/wellbeing_p12_test.dart' show Harness;

void main() {
  for (final active in [false, true]) {
    testWidgets(
      'save always keeps local history and respects Privacy (active=$active)',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final h = Harness();
        await h.api.sessions.connect();
        h.server.active = active;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push<bool>(
                    MaterialPageRoute<bool>(
                      builder: (_) => EunoraRegistrarAnimoEnergiaPage(
                        store: h.store,
                        onTabSelected: (_) {},
                      ),
                    ),
                  ),
                  child: const Text('Abrir registro'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Abrir registro'));
        await tester.pumpAndSettle();
        expect(find.byType(SwitchListTile), findsNothing);
        expect(find.text('Guardar en mi historial de bienestar'), findsNothing);
        final mood = find.byKey(const ValueKey('mood_value_4'));
        await tester.ensureVisible(mood);
        await tester.tap(mood);
        final energy = find.byKey(const ValueKey('energy_value_3'));
        await tester.ensureVisible(energy);
        await tester.tap(energy);
        await tester.pumpAndSettle();
        final save = find.byKey(const ValueKey('mood_energy_save'));
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(h.store.latest!.mood, 4);
        expect(h.store.latest!.energy, 3);
        expect(h.server.rows.length, active ? 1 : 0);
        expect(h.server.consentWrites, isEmpty);
        expect(find.text('Abrir registro'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('registration fits a normal screen and centers privacy copy', (
    tester,
  ) async {
    // Use the application's typography, not the test-only Ahem font.
    await tester.runAsync(() async {
      final loader = FontLoader('Inter')
        ..addFont(rootBundle.load('assets/fonts/Inter.ttf'));
      await loader.load();
    });
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final h = Harness();
    await h.api.sessions.connect();
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraRegistrarAnimoEnergiaPage(
          store: h.store,
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final text in [
      '¿Cómo te sientes hoy?',
      'Registra cómo estás en este momento, sin juicios ni presión.',
      'La nota se guarda solo en este dispositivo.',
      'Puedes gestionar si compartes ánimo y energía desde Privacidad y permisos.',
    ]) {
      expect(tester.widget<Text>(find.text(text)).textAlign, TextAlign.center);
    }
    expect(find.textContaining('Tu registro se guarda'), findsNothing);
    expect(find.textContaining('Tu registro es personal'), findsNothing);
    final save = find.byKey(const ValueKey('mood_energy_save'));
    final scroll = find.byType(SingleChildScrollView);
    final viewport = tester.getRect(scroll);
    final button = tester.getRect(save);
    expect(button.top, greaterThanOrEqualTo(viewport.top));
    expect(button.bottom, lessThanOrEqualTo(viewport.bottom + 0.01));
    expect(tester.takeException(), isNull);
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'history supports compact width and deletion of an older record',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = MoodEnergyStore();
      await store.save(
        mood: 4,
        energy: 2,
        note: 'nota privada',
        recordedAt: DateTime.now().subtract(const Duration(days: 10)),
      );
      await tester.pumpWidget(
        MaterialApp(home: WellbeingHistoryPage(store: store)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('nota privada'), findsOneWidget);
      expect(find.text('Consultar servidor'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.byTooltip('Eliminar registro'));
      await tester.tap(find.byTooltip('Eliminar registro'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eliminar'));
      await tester.pumpAndSettle();
      expect(store.entries, isEmpty);
      expect(find.text('Aún no hay registros.'), findsOneWidget);
    },
  );

  testWidgets('history shows recent records first and no technical controls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = MoodEnergyStore();
    final now = store.calendarNow;
    await store.save(mood: 4, energy: 3, note: 'Registro reciente');
    await store.save(
      mood: 3,
      energy: 2,
      note: 'Registro anterior',
      recordedAt: DateTime(now.year, now.month, now.day - 1, 9, 15),
    );
    final older = DateTime(now.year, now.month, now.day - 10, 10, 30);
    await store.save(mood: 1, energy: 1, recordedAt: older);
    await tester.pumpWidget(
      MaterialApp(home: WellbeingHistoryPage(store: store)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Historial de bienestar'), findsOneWidget);
    String two(int value) => value.toString().padLeft(2, '0');
    expect(
      find.text('${two(older.day)}/${two(older.month)}/${older.year} · 10:30'),
      findsOneWidget,
    );
    expect(find.textContaining('Hoy ·'), findsOneWidget);
    expect(find.textContaining('Ayer ·'), findsOneWidget);
    expect(find.text('Bien'), findsOneWidget);
    expect(find.text('Energía 3 de 5'), findsOneWidget);
    expect(find.byIcon(Icons.battery_3_bar), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Registro reciente')).dy,
      lessThan(tester.getTopLeft(find.text('Registro anterior')).dy),
    );
    for (final text in [
      'Opciones de datos',
      'Consultar servidor',
      'Exportar dispositivo',
      'Exportar local y servidor',
      'Reintentar',
    ]) {
      expect(find.text(text), findsNothing);
    }
    expect(find.textContaining('Datos y privacidad'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'history refreshes automatically and retries an offline deletion only on error',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final h = Harness();
      await h.api.sessions.connect();
      await h.share();
      final shared = h.store.entries.single.id!;
      h.server.active = false;
      await h.store.save(mood: 3, energy: 4, note: 'NOTA LOCAL');
      await tester.pumpWidget(
        MaterialApp(home: WellbeingHistoryPage(store: h.store)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Reintentar'), findsNothing);
      expect(
        h.server.allRequests.any(
          (r) =>
              r.method == 'GET' && r.url.path.endsWith('/wellbeing-check-ins'),
        ),
        isTrue,
      );
      await tester.tap(find.byTooltip('Eliminar registro').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(h.store.entries, hasLength(2));

      h.server.offline = true;
      await tester.ensureVisible(find.byTooltip('Eliminar registro').last);
      await tester.tap(find.byTooltip('Eliminar registro').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eliminar'));
      await tester.pumpAndSettle();
      expect(h.store.entries, hasLength(1));
      expect(h.server.rows.containsKey(shared), isTrue);
      expect(find.text('Reintentar'), findsOneWidget);

      h.server.offline = false;
      h.server.rows['server-record'] = {
        'id': 'server-record',
        'mood': 5,
        'energy': 3,
        'time_zone': 'America/Santiago',
        'recorded_at': DateTime.now().toUtc().toIso8601String(),
      };
      await tester.ensureVisible(find.text('Reintentar'));
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(h.server.rows.containsKey(shared), isFalse);
      expect(
        h.server.allRequests.where((r) => r.method == 'DELETE'),
        hasLength(2),
      );
      expect(h.store.entries, hasLength(2));
      expect(find.text('Muy bien'), findsOneWidget);
      expect(find.text('NOTA LOCAL'), findsOneWidget);
      expect(find.text('Reintentar'), findsNothing);
      expect(find.textContaining('America/Santiago'), findsNothing);
      expect(
        h.server.allRequests.any(
          (r) => r.body.contains('NOTA') || r.url.toString().contains('NOTA'),
        ),
        isFalse,
      );
      expect(h.server.consentWrites, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
