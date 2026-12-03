import 'package:eunora/features/auth/auth.dart';
import 'package:eunora/features/onboarding/onboarding.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('la selección de cuenta expone las tres rutas', (tester) async {
    var selected = '';
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraOnboardingAccountChoicePage(
          onCreateAccount: () => selected = 'create',
          onSignIn: () => selected = 'sign-in',
          onContinueWithoutAccount: () => selected = 'anonymous',
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('account-choice-create')));
    expect(selected, 'create');

    await tester.tap(find.byKey(const Key('account-choice-existing')));
    expect(selected, 'sign-in');

    await tester.ensureVisible(
      find.byKey(const Key('account-choice-anonymous')),
    );
    await tester.tap(find.byKey(const Key('account-choice-anonymous')));
    expect(selected, 'anonymous');
  });

  testWidgets('crear cuenta valida y entrega los datos simulados', (
    tester,
  ) async {
    EunoraOnboardingAccountResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraOnboardingCreateAccountPage(
          onFinished: (value) => result = value,
          onSignIn: () {},
          onAnonymous: () {},
        ),
      ),
    );

    await tester.enterText(find.byKey(const Key('create-name')), 'Tania');
    await tester.enterText(
      find.byKey(const Key('create-email')),
      'tania@eunora.cl',
    );
    await tester.enterText(
      find.byKey(const Key('create-password')),
      'eunora123',
    );
    await tester.enterText(
      find.byKey(const Key('create-confirm-password')),
      'eunora123',
    );
    await tester.ensureVisible(find.byKey(const Key('create-consent')));
    await tester.tap(find.byKey(const Key('create-consent')));
    await tester.ensureVisible(find.byKey(const Key('create-submit')));
    await tester.tap(find.byKey(const Key('create-submit')));

    expect(result?.mode, EunoraAccountMode.email);
    expect(result?.displayName, 'Tania');
    expect(result?.email, 'tania@eunora.cl');
  });

  testWidgets('el inicio con correo abre el formulario y devuelve la sesión', (
    tester,
  ) async {
    EunoraOnboardingAccountResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraOnboardingSignInPage(onFinished: (value) => result = value),
      ),
    );

    await tester.enterText(
      find.byKey(const Key('sign-in-email-field')),
      'cuenta@eunora.cl',
    );
    await tester.enterText(
      find.byKey(const Key('sign-in-password-field')),
      'eunora123',
    );
    await tester.ensureVisible(find.byKey(const Key('sign-in-submit')));
    await tester.tap(find.byKey(const Key('sign-in-submit')));
    await tester.pumpAndSettle();

    expect(result?.mode, EunoraAccountMode.email);
    expect(result?.email, 'cuenta@eunora.cl');
  });

  testWidgets('Google confirma la sesión simulada antes de continuar', (
    tester,
  ) async {
    EunoraOnboardingAccountResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraOnboardingSignInPage(onFinished: (value) => result = value),
      ),
    );

    await tester.tap(find.byKey(const Key('sign-in-google')));
    await tester.pumpAndSettle();
    expect(find.text('Sesión iniciada'), findsOneWidget);
    expect(result, isNull);

    await tester.tap(find.byKey(const Key('google-session-continue')));
    await tester.pumpAndSettle();
    expect(result?.mode, EunoraAccountMode.google);
  });

  testWidgets('el perfil anónimo actualiza su inicial y entrega el apodo', (
    tester,
  ) async {
    EunoraOnboardingAccountResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraOnboardingAnonymousProfilePage(
          onFinished: (value) => result = value,
        ),
      ),
    );

    await tester.enterText(find.byKey(const Key('anonymous-name')), 'Luna');
    await tester.pump();
    expect(find.text('L'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('anonymous-submit')));
    await tester.tap(find.byKey(const Key('anonymous-submit')));

    expect(result?.mode, EunoraAccountMode.anonymous);
    expect(result?.displayName, 'Luna');
  });

  testWidgets('las pantallas de cuenta no desbordan en 320 por 640', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final pages = <String, Widget>{
      'selección de cuenta': EunoraOnboardingAccountChoicePage(
        onCreateAccount: () {},
        onSignIn: () {},
        onContinueWithoutAccount: () {},
      ),
      'crear cuenta': EunoraOnboardingCreateAccountPage(
        onFinished: (_) {},
        onSignIn: () {},
        onAnonymous: () {},
      ),
      'iniciar sesión': EunoraOnboardingSignInPage(onFinished: (_) {}),
      'perfil anónimo': EunoraOnboardingAnonymousProfilePage(
        onFinished: (_) {},
      ),
    };

    for (final entry in pages.entries) {
      await tester.pumpWidget(MaterialApp(home: entry.value));
      await tester.pump();
      expect(
        tester.takeException(),
        isNull,
        reason: 'La pantalla "${entry.key}" se desbordó en 320 x 640.',
      );
    }
  });
}
