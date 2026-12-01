import 'package:eunora/features/wellbeing/data/mood_energy_store.dart';
import 'package:eunora/features/wellbeing/pages/wellbeing_history_page.dart';
import 'package:eunora/features/wellbeing/pages/registrar_animo_energia_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/wellbeing_p12_test.dart' show Harness;

void main() {
  testWidgets(
    'everyday wellbeing form keeps sharing optional and legal details in an information dialog',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 800);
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
      final toggle = find.byKey(const ValueKey('wellbeing_share'));
      await tester.ensureVisible(toggle);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(find.textContaining('wellbeing-v1'), findsNothing);
      expect(find.textContaining('90 días'), findsNothing);
      expect(find.text('Guardar en mi historial de bienestar'), findsOneWidget);
      await tester.tap(find.byKey(const Key('wellbeing-sharing-info')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('wellbeing-v1'), findsOneWidget);
      expect(h.server.consentWrites, isEmpty);
      await tester.tap(find.text('Entendido'));
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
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

  testWidgets('export omits notes until explicitly selected', (tester) async {
    final store = MoodEnergyStore();
    await store.save(mood: 4, energy: 3, note: 'nota privada');
    await tester.pumpWidget(
      MaterialApp(home: WellbeingHistoryPage(store: store)),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('wellbeing_data_options')),
    );
    await tester.tap(find.text('Opciones de datos'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Exportar dispositivo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exportar dispositivo'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      isNot(contains('nota privada')),
    );
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Exportar dispositivo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exportar dispositivo'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      contains('nota privada'),
    );
  });

  testWidgets(
    'secondary data actions recover deletion and export server records with local notes at 360px',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final h = Harness();
      await h.api.sessions.connect();
      await h.share();
      final shared = h.store.entries.single.id!;
      await h.store.save(mood: 3, energy: 4, note: 'NOTA LOCAL');
      await tester.pumpWidget(
        MaterialApp(home: WellbeingHistoryPage(store: h.store)),
      );
      await tester.pumpAndSettle();
      // A cancelled confirmation must not delete anything.
      await tester.tap(find.byTooltip('Eliminar registro').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(h.store.entries, hasLength(2));
      // Delete the shared record while offline, keeping recovery available.
      h.server.offline = true;
      await tester.ensureVisible(find.byTooltip('Eliminar registro').last);
      await tester.tap(find.byTooltip('Eliminar registro').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eliminar'));
      await tester.pumpAndSettle();
      expect(h.store.entries, hasLength(1));
      expect(h.server.rows.containsKey(shared), isTrue);
      await tester.ensureVisible(
        find.byKey(const ValueKey('wellbeing_data_options')),
      );
      await tester.tap(find.text('Opciones de datos'));
      await tester.pumpAndSettle();
      h.server.offline = false;
      await tester.ensureVisible(find.text('Reintentar envíos y borrados'));
      await tester.tap(find.text('Reintentar envíos y borrados'));
      await tester.pumpAndSettle();
      expect(h.server.rows.containsKey(shared), isFalse);
      expect(
        h.server.allRequests.where((r) => r.method == 'DELETE'),
        hasLength(2),
      );
      h.server.rows['server-record'] = {
        'id': 'server-record',
        'mood': 5,
        'energy': 3,
        'time_zone': 'America/Santiago',
        'recorded_at': DateTime.now().toUtc().toIso8601String(),
      };
      await tester.ensureVisible(find.byType(CheckboxListTile));
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Exportar local y servidor'));
      await tester.tap(find.text('Exportar local y servidor'));
      await tester.pumpAndSettle();
      final exported = tester
          .widget<SelectableText>(find.byType(SelectableText))
          .data!;
      expect(exported, contains('server-record'));
      expect(exported, contains('NOTA LOCAL'));
      expect(exported, isNot(contains(shared)));
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();
      expect(h.store.entries, hasLength(2));
      expect(
        h.server.allRequests.any(
          (r) => r.body.contains('NOTA') || r.url.toString().contains('NOTA'),
        ),
        isFalse,
      );
      expect(h.server.consentWrites, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );
}
