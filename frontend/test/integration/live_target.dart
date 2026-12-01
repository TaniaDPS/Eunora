import 'dart:convert';
import 'dart:io';

Uri validateLiveTarget(String url, String run) {
  final uri = Uri.tryParse(url);
  if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(run) ||
      uri == null ||
      uri.scheme != 'http' ||
      uri.host != '127.0.0.1' ||
      !uri.hasPort ||
      uri.port < 1024 ||
      uri.port == 8000 ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.path != '/api/v1') {
    throw StateError('Live tests require the isolated API runner');
  }
  return uri;
}

Future<String> verifiedLiveTarget({
  String url = const String.fromEnvironment('EUNORA_API_BASE_URL'),
  String run = const String.fromEnvironment('EUNORA_RUN_ID'),
}) async {
  final uri = validateLiveTarget(url, run);
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  try {
    final request = await client.getUrl(uri.replace(path: '/_local/identity'));
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode != 200 ||
        jsonDecode(await utf8.decoder.bind(response).join())['run'] != run) {
      throw StateError('Unexpected API identity');
    }
    return url;
  } finally {
    client.close(force: true);
  }
}
