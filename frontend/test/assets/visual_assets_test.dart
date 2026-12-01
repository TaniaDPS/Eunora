import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final asset in <String>[
    'assets/images/banners/my_message_banner.png',
    'assets/icons/features/compass.png',
    'assets/icons/decorative/sparkles.png',
  ]) {
    test('El recurso visual está disponible: $asset', () async {
      final data = await rootBundle.load(asset);
      expect(data.lengthInBytes, greaterThan(0));
    });
  }
}
