import 'dart:convert';

import 'package:eunora/core/api/api_client.dart';
import 'package:eunora/core/api/local_content.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client_test.dart' show MemoryCredentials;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('preset labels come from API once; local private labels remain authoritative', () async {
    var catalogReads = 0;
    final transport = ApiTransport(
      baseUrl: 'https://labels.test/api/v1',
      client: MockClient((request) async {
        final path = request.url.path;
        Object data;
        if (path.endsWith('/sessions/anonymous')) {
          data = {'profile_id': 'owner'};
        } else if (path.endsWith('/sessions/me')) {
          data = {'id': 'owner'};
        } else if (path.endsWith('/catalog/labels')) {
          catalogReads++;
          data = {
            'a.preset': {'title': 'Desde el servidor', 'category': 'study'},
          };
        } else {
          throw StateError('Unexpected read');
        }
        return http.Response(
          jsonEncode(data),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    final api = ApiClient(
      transport,
      AnonymousSessions(transport, MemoryCredentials()),
    );
    await api.sessions.connect();
    final local = LocalContent(api);
    const row = {'label_kind': 'preset', 'label_key': 'a.preset'};
    expect(
      (await local.readLabel('goals', 'one', row))['title'],
      'Desde el servidor',
    );
    expect((await local.readLabel('tasks', 'two', row))['category'], 'study');
    await local.write('goals', 'one', {'title': 'Mi texto privado'});
    expect(
      (await local.readLabel('goals', 'one', row))['title'],
      'Mi texto privado',
    );
    expect(
      await local.read('tasks', 'two'),
      isEmpty,
      reason: 'Public presets are not saved as private mobile data.',
    );
    expect(
      await local.readLabel('goals', 'custom', const {
        'label_kind': 'custom_local',
        'label_key': null,
      }),
      isEmpty,
    );
    expect(catalogReads, 1);
  });
}
