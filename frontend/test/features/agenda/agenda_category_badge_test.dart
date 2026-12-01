import 'package:eunora/core/theme/eunora_tokens.dart';
import 'package:eunora/features/agenda/agenda.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'all five categories use the same badge for scheduled and flexible cards at 320px',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = AgendaSessionStore(seedDemo: false);
      final day = DateUtils.dateOnly(DateTime.now());
      for (final kind in AgendaActivityKind.values) {
        for (final scheduled in [true, false]) {
          store.items.add(
            AgendaItem(
              id: '${kind.name}-$scheduled',
              title: 'Actividad ${kind.label}',
              subtitle: 'Descripción propia',
              kind: kind,
              time: scheduled ? const TimeOfDay(hour: 10, minute: 0) : null,
              scheduledDate: day,
            ),
          );
        }
      }
      await tester.pumpWidget(
        MaterialApp(home: EunoraAgendaPage(store: store)),
      );
      await tester.pumpAndSettle();
      final decorations = <AgendaActivityKind, BoxDecoration>{};
      for (final scheduled in [true, false]) {
        if (!scheduled) {
          await tester.ensureVisible(find.text('Sin horario'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Sin horario'));
          await tester.pumpAndSettle();
        }
        for (final kind in AgendaActivityKind.values) {
          final badge = find.byKey(
            ValueKey('agenda_category_badge_${kind.name}-$scheduled'),
          );
          await tester.scrollUntilVisible(
            badge,
            120,
            scrollable: find.descendant(
              of: find.byKey(const ValueKey('agenda_scroll')),
              matching: find.byType(Scrollable),
            ),
          );
          final decoration =
              tester.widget<Container>(badge).decoration! as BoxDecoration;
          expect(
            find.descendant(of: badge, matching: find.text(kind.label)),
            findsOneWidget,
          );
          if (scheduled) {
            decorations[kind] = decoration;
          } else {
            expect(decoration, decorations[kind]);
          }
        }
        expect(tester.takeException(), isNull);
      }
      expect(
        decorations[AgendaActivityKind.study]!.color,
        EunoraTokens.blue400.withValues(alpha: .12),
      );
      expect(
        decorations[AgendaActivityKind.work]!.color,
        EunoraTokens.amber400.withValues(alpha: .12),
      );
    },
  );
}
