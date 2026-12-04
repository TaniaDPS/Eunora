import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../../core/api/api_client.dart';
import '../../../core/config/app_config.dart';
import '../domain/auth_account_models.dart';

/// Exchanges a Google identity token for the existing Eunora session.
abstract final class GoogleAccountService {
  static Future<void>? _initialization;

  static bool get isAvailable =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      AppConfig.googleClientId.trim().isNotEmpty;

  static Future<EunoraOnboardingAccountResult?> signIn(
    AnonymousSessions sessions, {
    bool linkCurrentProfile = false,
    String? localNickname,
    Future<void> Function()? onCreated,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      throw const ApiException(
        null,
        'El acceso con Google está disponible en Android.',
      );
    }
    if (AppConfig.googleClientId.trim().isEmpty) {
      throw const ApiException(
        null,
        'El acceso con Google todavía no está configurado.',
      );
    }
    final google = GoogleSignIn.instance;
    try {
      await (_initialization ??= google.initialize(
        serverClientId: AppConfig.googleClientId,
      ));
      final account = await google.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const ApiException(
          null,
          'Google no pudo confirmar tu identidad. Reintenta.',
        );
      }
      final created = await sessions.loginWithGoogle(
        idToken,
        account.email,
        linkCurrentProfile: linkCurrentProfile,
        localNickname: localNickname,
      );
      if (created) await onCreated?.call();
      return EunoraOnboardingAccountResult(
        mode: EunoraAccountMode.google,
        displayName: account.displayName,
        email: sessions.accountEmail,
      );
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      throw const ApiException(
        null,
        'No pudimos completar el acceso con Google. Reintenta.',
      );
    } finally {
      // Google tokens are not persisted by Eunora. A later login can choose again.
      try {
        await google.signOut();
      } catch (_) {
        // A provider sign-out failure must not invalidate a committed Eunora session.
      }
    }
  }
}
