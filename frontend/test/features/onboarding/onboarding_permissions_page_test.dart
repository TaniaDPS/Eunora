import 'dart:async';

import 'package:eunora/features/onboarding/onboarding.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('unsupported permissions cannot simulate a grant', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var requests = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraOnboardingPermissionsPage(
          showCalendar: false,
          loadStatuses: () async => {
            EunoraPermissionType.appUsage: EunoraPermissionStatus.unavailable,
            EunoraPermissionType.notifications: EunoraPermissionStatus.unavailable,
          },
          onPermissionRequested: (_, _) async {
            requests++;
            return EunoraPermissionStatus.granted;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No disponible'), findsNWidgets(2));
    await tester.tap(find.byKey(const Key('permission-card-appUsage')));
    await tester.pumpAndSettle();
    expect(requests, 0);
    expect(find.text('Concedido'), findsNothing);
    expect(find.byKey(const Key('permissions-continue-button')), findsOneWidget);
  });

  testWidgets('real permission cards fit at 320px with enlarged text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: EunoraOnboardingPermissionsPage(
            showCalendar: false,
            loadStatuses: () async => {
              EunoraPermissionType.appUsage: EunoraPermissionStatus.pending,
            },
            onPermissionRequested: (_, _) async => null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('permissions-continue-button')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'real permissions stay pending until native confirmation and refresh after Settings',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final initial =
          Completer<Map<EunoraPermissionType, EunoraPermissionStatus>>();
      var reads = 0, requests = 0;
      var granted = false;
      var failRead = false;
      await tester.pumpWidget(
        MaterialApp(
          home: EunoraOnboardingPermissionsPage(
            showCalendar: false,
            loadStatuses: () async {
              reads++;
              if (reads == 1) return initial.future;
              if (failRead) throw StateError('Native status unavailable');
              return {
                EunoraPermissionType.appUsage: granted
                    ? EunoraPermissionStatus.granted
                    : EunoraPermissionStatus.pending,
              };
            },
            onPermissionRequested: (_, _) async {
              requests++;
              return EunoraPermissionStatus.granted;
            },
          ),
        ),
      );
      expect(find.text('Concedido'), findsNothing);
      expect(find.byKey(const Key('permission-card-calendar')), findsNothing);
      initial.complete({
        EunoraPermissionType.appUsage: EunoraPermissionStatus.pending,
      });
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('permission-card-appUsage')));
      await tester.pumpAndSettle();
      expect(requests, 1);
      expect(
        find.text('Concedido'),
        findsNothing,
        reason: 'Opening Settings is not a grant.',
      );
      expect(find.byKey(const Key('permission-allow-button')), findsNothing);
      granted = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Concedido'), findsOneWidget);
      failRead = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(
        find.text('Concedido'),
        findsNothing,
        reason: 'A failed native check cannot retain a grant.',
      );
    },
  );
  testWidgets('permite conceder una autorización desde la simulación', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    EunoraPermissionType? changedPermission;
    EunoraPermissionStatus? changedStatus;

    await tester.pumpWidget(
      MaterialApp(
        home: EunoraOnboardingPermissionsPage(
          onPermissionStatusChanged: (permission, status) {
            changedPermission = permission;
            changedStatus = status;
          },
        ),
      ),
    );

    expect(find.text('Pendiente'), findsOneWidget);

    await tester.tap(find.byKey(const Key('permission-card-notifications')));
    await tester.pumpAndSettle();

    expect(
      find.text(
        '¿Quieres recibir recordatorios y sugerencias suaves de Eunora?',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('permission-allow-button')));
    await tester.pumpAndSettle();

    expect(find.text('Pendiente'), findsNothing);
    expect(find.text('Concedido'), findsNWidgets(2));
    expect(changedPermission, EunoraPermissionType.notifications);
    expect(changedStatus, EunoraPermissionStatus.granted);
  });

  testWidgets('admite reemplazar la simulación por un solicitador real', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: EunoraOnboardingPermissionsPage(
          onPermissionRequested: (permission, currentStatus) async {
            expect(permission, EunoraPermissionType.appUsage);
            expect(currentStatus, EunoraPermissionStatus.granted);
            return EunoraPermissionStatus.notConnected;
          },
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('permission-card-appUsage')));
    await tester.pump();

    expect(find.byKey(const Key('permission-allow-button')), findsNothing);
    expect(find.text('No conectado'), findsNWidgets(2));
  });
}
