import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AndroidPrivacy {
  const AndroidPrivacy();
  static const channel = MethodChannel('eunora/privacy');
  Future<bool> saveExport(String content, {String? owner}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    return await channel.invokeMethod<bool>('saveExport', {
          'content': content,
          'owner': owner,
        }) ??
        false;
  }

  Future<void> discard(String owner) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await channel.invokeMethod<void>('discard', {'owner': owner});
  }
}
