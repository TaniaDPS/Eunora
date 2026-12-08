import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/features/wellbeing/widgets/wellbeing_entry_card.dart';
import 'package:eunora/features/wellbeing/wellbeing.dart';
import 'package:eunora/features/home/data/demo/demo_home_repository.dart';
import 'package:eunora/app/eunora_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  void viewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets(
    'Inicio resume el ánimo y la energía registrados, no el dato demo',
    (tester) async {
      viewport(tester);
      await MoodEnergyStore.shared.save(mood: 1, energy: 2);
      await tester.pumpWidget(
        EunoraApp(
          dependencies: AppDependencies(homeRepository: DemoHomeRepository()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('A tu ritmo'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('home_metric_mood_energy')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Hoy lista registros reales y semana y mes reaccionan al guardado',
    (tester) async {
      viewport(tester);
      final store = MoodEnergyStore();
      final repository = MoodEnergyWellbeingRepository(
        base: EmptyWellbeingRepository(),
        store: store,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraAnalyticsWellbeingPage(
            repository: repository,
            moodEnergyStore: store,
            onTabSelected: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // La semana comienza sin valores ni gráficos inventados.
      expect(find.text('Sin registros para este período.'), findsOneWidget);
      final now = DateTime.now();
      await store.save(
        mood: 1,
        energy: 2,
        note: 'Primera valoración',
        recordedAt: DateTime(now.year, now.month, now.day, 9, 15),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sin registros para este período.'), findsNothing);

      await store.save(
        mood: 4,
        energy: 5,
        note: 'Segunda valoración',
        recordedAt: DateTime(now.year, now.month, now.day, 17, 30),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('wellbeing_period_0')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('wellbeing_chart')), findsNothing);
      expect(
        find.byKey(const ValueKey('wellbeing_today_entries')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('wellbeing_today_entry_0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('wellbeing_today_entry_1')),
        findsOneWidget,
      );
      expect(find.text('17:30'), findsOneWidget);
      expect(find.text('09:15'), findsOneWidget);
      expect(find.text('Muy mal'), findsOneWidget);
      expect(find.text('Energía 5 de 5'), findsOneWidget);
      expect(find.byType(WellbeingEntryCard), findsNWidgets(2));

      await tester.tap(find.byKey(const ValueKey('wellbeing_period_2')));
      await tester.pumpAndSettle();
      expect(find.text('Estado de ánimo este mes'), findsOneWidget);
      expect(find.byKey(const ValueKey('wellbeing_chart')), findsOneWidget);
      expect(find.text('Sin registros para este período.'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'Los registros reales se entregan a Analítica y conservan su hora',
    () async {
      final store = MoodEnergyStore();
      final now = DateTime.now();
      await store.save(
        mood: 1,
        energy: 5,
        recordedAt: DateTime(now.year, now.month, now.day, 13, 42),
      );
      final records = await MoodEnergyWellbeingRepository(
        base: EmptyWellbeingRepository(),
        store: store,
      ).loadRecords();
      expect(records, hasLength(1));
      expect(records.single.mood, 1);
      expect(records.single.energy, 5);
      expect(records.single.recordedAt!.hour, 13);
    },
  );
}
