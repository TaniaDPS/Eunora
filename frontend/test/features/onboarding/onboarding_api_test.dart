import 'dart:async';

import 'package:eunora/features/auth/pages/anonymous_profile_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'API onboarding requires the notice and waits for a successful connection',
    (tester) async {
      final connected = Completer<void>();
      var calls = 0;
      var finished = false;
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraOnboardingAnonymousProfilePage(
            onConnect: () {
              calls++;
              return connected.future;
            },
            onFinished: (_) => finished = true,
          ),
        ),
      );
      await tester.enterText(find.byKey(const Key('anonymous-name')), 'Prueba');
      final submit = find.byKey(const Key('anonymous-submit'));
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pump();
      expect(calls, 0);
      expect(finished, isFalse);
      final notice = find.byKey(const Key('anonymous-privacy-notice'));
      await tester.ensureVisible(notice);
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pump();
      expect(calls, 1);
      expect(finished, isFalse);
      expect(tester.widget<ElevatedButton>(submit).onPressed, isNull);
      connected.complete();
      await tester.pumpAndSettle();
      expect(finished, isTrue);
    },
  );

  testWidgets('ONB04 separates name, notice and connection errors', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraOnboardingAnonymousProfilePage(
          onConnectWithName: (_) async {
            calls++;
            throw StateError('offline');
          },
          onFinished: (_) =>
              fail('A failed connection cannot finish onboarding'),
        ),
      ),
    );
    final submit = find.byKey(const Key('anonymous-submit'));
    final name = find.byKey(const Key('anonymous-name'));
    final notice = find.byKey(const Key('anonymous-privacy-notice'));
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(
      find.text('Escribe un nombre o apodo para continuar.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('anonymous-notice-error')), findsNothing);
    await tester.ensureVisible(name);
    await tester.enterText(name, 'Ana');
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('anonymous-notice-error')), findsOneWidget);
    expect(find.text('Podrás cambiarlo después desde Perfil.'), findsOneWidget);
    expect(calls, 0);
    await tester.ensureVisible(notice);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('anonymous-notice-error')), findsNothing);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.byKey(const Key('anonymous-connection-error')), findsOneWidget);
    expect(find.byKey(const Key('anonymous-notice-error')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ONB04 storage details preserve name and notice selection', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraOnboardingAnonymousProfilePage(
          onConnectWithName: (_) async {
            calls++;
          },
          onFinished: (_) {},
        ),
      ),
    );
    final name = find.byKey(const Key('anonymous-name'));
    final notice = find.byKey(const Key('anonymous-privacy-notice'));
    final detail = find.byKey(const Key('anonymous-storage-detail'));
    await tester.enterText(name, 'Ana');
    await tester.ensureVisible(notice);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.ensureVisible(detail);
    await tester.tap(detail);
    await tester.pumpAndSettle();
    expect(find.text('Cómo se guardan tus datos'), findsOneWidget);
    expect(find.text('En este teléfono'), findsOneWidget);
    expect(find.text('En Eunora'), findsOneWidget);
    expect(find.text('Si después creas una cuenta'), findsOneWidget);
    await tester.tap(find.byKey(const Key('anonymous-storage-done')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(name).controller!.text, 'Ana');
    expect(tester.widget<CheckboxListTile>(notice).value, isTrue);
    expect(calls, 0);
    expect(tester.takeException(), isNull);
  });
}
