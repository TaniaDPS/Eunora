import 'package:flutter_test/flutter_test.dart';

import '../integration/live_target.dart';

void main() {
  test('rejects foreign targets and missing runner identity before HTTP', () {
    final run = 'a' * 32;
    for (final url in [
      'https://other.invalid:32123/api/v1',
      'http://127.0.0.1:8000/api/v1',
      'http://localhost:32123/api/v1',
      'http://127.0.0.1:32123/api/v1?other=yes',
    ]) {
      expect(() => validateLiveTarget(url, run), throwsStateError);
    }
    const local = 'http://127.0.0.1:32123/api/v1';
    expect(() => validateLiveTarget(local, ''), throwsStateError);
    expect(validateLiveTarget(local, run).port, 32123);
  });
}
