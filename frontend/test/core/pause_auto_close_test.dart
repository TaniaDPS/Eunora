import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_pause_executions_p11_test.dart' show PauseHarness;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('completed rating survives a lost response', () async {
    final h = PauseHarness();
    await h.connect();
    await h.pauses.start('meditation');
    h.server.loseFinish = true;
    await expectLater(
      h.pauses.finish(completed: true, effectiveSeconds: 0, helpfulness: 5),
      throwsException,
    );
    expect(
      (await h.pauses.pending())!['finish']['result']['perceived_helpfulness'],
      5,
    );
    await h.pauses.closeInterrupted();
    expect(h.server.rows.values.single['status'], 'completed');
    expect(h.server.rows.values.single['result']['perceived_helpfulness'], 5);
    final patches = h.server.requests
        .where((r) => r.method == 'PATCH')
        .toList();
    expect(patches.first.body, patches.last.body);
    expect(await h.pauses.pending(), isNull);
  });

  test(
    'interrupted exercise closes as abandoned without guessed duration',
    () async {
      final h = PauseHarness();
      await h.connect();
      await h.pauses.start('walk');
      h.restartRecorder();
      await h.pauses.closeInterrupted();
      expect(h.server.rows.values.single['status'], 'abandoned');
      expect(h.server.rows.values.single['effective_seconds'], isNull);
      expect(await h.pauses.pending(), isNull);
      await h.pauses.start('sensory');
      expect(h.server.rows.length, 2);
    },
  );

  test('failed closure preserves the pending operation', () async {
    final h = PauseHarness();
    await h.connect();
    await h.pauses.start('walk');
    h.server.failure = 500;
    await expectLater(h.pauses.closeInterrupted(), throwsException);
    expect(await h.pauses.pending(), isNotNull);
    h.server.failure = null;
    await h.pauses.closeInterrupted();
    expect(await h.pauses.pending(), isNull);
  });

  test(
    'rejected absent start is cleared without recording a completion',
    () async {
      final h = PauseHarness();
      await h.connect();
      h.server.failure = 422;
      await expectLater(h.pauses.start('walk'), throwsException);
      await h.pauses.closeInterrupted();
      expect(await h.pauses.pending(), isNull);
      expect(h.server.rows, isEmpty);
    },
  );

  test('existing terminal result is not overwritten', () async {
    final h = PauseHarness();
    await h.connect();
    await h.pauses.start('walk');
    h.server.rows.values.single['status'] = 'completed';
    await h.pauses.closeInterrupted();
    expect(h.server.rows.values.single['status'], 'completed');
    expect(h.server.requests.where((r) => r.method == 'PATCH'), isEmpty);
    expect(await h.pauses.pending(), isNull);
  });
}
