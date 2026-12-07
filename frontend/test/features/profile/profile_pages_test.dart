import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eunora/features/profile/profile.dart';
import 'package:eunora/features/auth/auth.dart';

void main() {
  testWidgets('Perfil abre las pantallas de datos, cuenta y preferencias', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final userStore = EunoraUserStore(persist: false);
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraProfilePage(onTabSelected: (_) {}, userStore: userStore),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Perfil'), findsNWidgets(2));
    expect(find.text('Privacidad y control'), findsOneWidget);
    expect(find.text('Preferencias'), findsOneWidget);

    await tester.tap(find.text('Datos y privacidad'));
    await tester.pumpAndSettle();
    expect(find.text('Lo que Eunora conoce'), findsOneWidget);
    expect(find.text('No pudimos consultar tus datos.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('profile-back')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Cuenta y acceso'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cuenta y acceso'));
    await tester.pumpAndSettle();
    expect(find.text('Tú eliges cómo usar Eunora.'), findsOneWidget);
    expect(find.text('Crear cuenta'), findsOneWidget);

    await tester.tap(find.text('Crear cuenta'));
    await tester.pumpAndSettle();
    expect(find.text('¿Ya tienes una cuenta?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('account-back')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('profile-back')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notificaciones'));
    await tester.pumpAndSettle();
    expect(find.text('Recordatorios que programas'), findsOneWidget);
    expect(find.text('Horario sin sugerencias'), findsOneWidget);
    expect(find.text('Avisos de la sesión'), findsNothing);
    expect(find.text('Resumen semanal'), findsNothing);
    expect(find.byType(Switch), findsNWidgets(4));
  });

  testWidgets('Permisos sin conexión nativa no inventa permisos ni cambios', (
    tester,
  ) async {
    var changed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraPrivacyPage(
          usagePermission: true,
          onUsagePermissionChanged: (_) => changed = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Permisos'), findsOneWidget);
    expect(find.text('Permisos del teléfono'), findsOneWidget);
    expect(find.text('Uso de apps'), findsOneWidget);
    expect(find.text('No disponible'), findsNWidgets(2));
    expect(find.text('Calendario'), findsNothing);
    expect(find.byType(Switch), findsNothing);
    await tester.tap(find.text('Uso de apps'));
    await tester.pumpAndSettle();
    expect(changed, isFalse);
    expect(find.text('Permitir'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Perfil se adapta a una pantalla compacta sin overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final userStore = EunoraUserStore(persist: false);
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraProfilePage(onTabSelected: (_) {}, userStore: userStore),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
  testWidgets('Intervenciones abre directamente el historial de Analítica', (
    tester,
  ) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraInterventionsPage(onOpenHistory: () async => opened = true),
      ),
    );

    await tester.ensureVisible(find.text('Ver mis intervenciones'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver mis intervenciones'));
    await tester.pump();

    expect(opened, isTrue);
  });

  testWidgets('Recordatorios permite elegir la anticipación', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: EunoraFocusRemindersPage()),
    );

    await tester.tap(find.text('Antes de una actividad'));
    await tester.pumpAndSettle();
    expect(find.text('¿Cuándo quieres que te recordemos?'), findsOneWidget);
    expect(find.byKey(const ValueKey('eunora_selection_page')), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);

    await tester.ensureVisible(find.text('30 minutos antes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30 minutos antes'));
    await tester.pumpAndSettle();

    expect(find.text('30 minutos antes'), findsOneWidget);
  });

  testWidgets('El nombre editado se comparte con Cuenta y acceso', (
    tester,
  ) async {
    final userStore = EunoraUserStore(persist: false);
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraProfilePage(onTabSelected: (_) {}, userStore: userStore),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Editar').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Tania');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(userStore.displayName, 'Tania');
    expect(find.text('Tania'), findsOneWidget);

    await tester.ensureVisible(find.text('Cuenta y acceso'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cuenta y acceso'));
    await tester.pumpAndSettle();
    expect(find.text('Tania'), findsOneWidget);
  });
}
