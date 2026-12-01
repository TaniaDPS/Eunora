import 'package:eunora/app/app_dependencies.dart';
import 'package:eunora/core/api/api_analytics.dart';
import 'package:eunora/core/config/app_config.dart';
import 'package:eunora/features/analytics/analytics.dart';
import 'package:eunora/features/goals/domain/progress_data.dart';
import 'package:eunora/features/wellbeing/wellbeing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('composition selects the configured analytics source', () {
    SharedPreferences.setMockInitialValues({});
    final dependencies = AppDependencies.forEnvironment();
    final matcher = switch (AppConfig.dataMode) {
      'api' => isA<ApiAnalyticsRepository>(),
      'demo' => isA<DemoAnalyticsRepository>(),
      'empty' => isA<EmptyAnalyticsRepository>(),
      _ => throw StateError('Unsupported test mode'),
    };
    expect(dependencies.analyticsRepository, matcher);
  });

  testWidgets('times passes both injected repositories into wellbeing', (
    tester,
  ) async {
    final progress = EmptyProgressRepository();
    final wellbeing = EmptyWellbeingRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: EunoraAnalyticsTimesPage(
          isDemo: true,
          progressRepository: progress,
          wellbeingRepository: wellbeing,
          onTabSelected: (_) {},
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('times_tab_bienestar')));
    await tester.pumpAndSettle();
    final page = tester.widget<EunoraAnalyticsWellbeingPage>(
      find.byType(EunoraAnalyticsWellbeingPage),
    );
    expect(page.repository, same(wellbeing));
    expect(page.progressRepository, same(progress));
  });
}
