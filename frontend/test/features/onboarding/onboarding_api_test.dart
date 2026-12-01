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
      await tester.tap(notice);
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
}
