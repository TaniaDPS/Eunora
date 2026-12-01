part of 'api_client.dart';

class SessionRecoveryException extends ApiException {
  const SessionRecoveryException(String message) : super(null, message);
}

/// One durable journal serializes creation, recovery, rotation and revocation.
/// A failed request never authorizes replacing an existing credential.
class AnonymousSessions extends ChangeNotifier {
  AnonymousSessions(
    this.transport,
    this.store, {
    this.noticeVersion = 'privacy-v1',
  });

  final ApiTransport transport;
  final CredentialStore store;
  final String noticeVersion;
  Future<void> _tail = Future.value();
  Future<void>? _accountChange;
  String? _token;
  String? _profileId;
  bool _unavailable = false;
  bool _deletionBlocked = false;
  Future<void> Function()? beforeRevoke;
  void Function()? afterRevoke;
  Future<void> Function()? stopPendingWrites;
  Future<void> Function()? beforeAccountChange;
  Future<void> Function(String)? afterAccountLogin;
  Future<void> Function()? stopFocusNotice;
  String? _accountEmail;
  String? get accountEmail => _accountEmail;

  String? get profileId => _profileId;
  bool get canStartNew => _unavailable;

  /// Local partition only; this does not authenticate or authorize HTTP requests.
  Future<String?> localProfileId() async {
    final saved = await _read();
    if (saved?['account_change'] != null) {
      throw const SessionRecoveryException(
        'Completa el cambio de cuenta pendiente antes de continuar.',
      );
    }
    if (saved?['profile_deletion'] is Json) {
      throw const SessionRecoveryException(
        'El borrado del perfil debe reconciliarse antes de continuar.',
      );
    }
    if (saved?['revoked'] == true || saved?['revocation_pending'] == true) {
      throw const SessionRecoveryException('La sesión está cerrada.');
    }
    return saved?['profile_id'] as String?;
  }

  Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return result;
  }

  Future<Json?> _read() async {
    final saved = await store.read();
    if (saved == null) return null;
    try {
      final value = jsonDecode(saved);
      if (value is! Json ||
          value['token'] is! String ||
          (value['token'] as String).isEmpty ||
          (value['profile_id'] != null &&
              (value['profile_id'] is! String ||
                  (value['profile_id'] as String).isEmpty)) ||
          (value['pending_rotation'] != null &&
              (value['pending_rotation'] is! String ||
                  (value['pending_rotation'] as String).isEmpty))) {
        throw const FormatException();
      }
      _deletionBlocked = value['profile_deletion'] is Json;
      return value;
    } on FormatException {
      _unavailable = true;
      throw const SessionRecoveryException(
        'No pudimos leer la credencial guardada. Se conservó sin reemplazarla.',
      );
    }
  }

  Future<bool> restore() async {
    final restored = await _serial(() async {
      final saved = await _read();
      if (saved == null) return false;
      if (_deletionBlocked) {
        throw const SessionRecoveryException(
          'Primero completa el borrado pendiente.',
        );
      }
      if (saved['account_change'] != null) {
        await _confirmAccountChange(saved);
      } else if (saved['account_candidate'] != null) {
        final candidate = saved['account_candidate'] as String;
        try {
          final account =
              await transport.send('GET', 'auth/me', token: candidate) as Json;
          await _acceptAccount(candidate, account, saved);
        } on ApiException catch (error) {
          if (error.status != 401) rethrow;
          throw const SessionRecoveryException(
            'Vuelve a iniciar cuenta para confirmar el acceso pendiente.',
          );
        }
      } else {
        await _checkedConnect();
      }
      return true;
    });
    if (restored) await _finishAccountChange();
    return restored;
  }

  Future<String> connect() => _serial(_checkedConnect);

  Future<String> _checkedConnect() async {
    try {
      return await _connect();
    } on ApiException catch (error) {
      if (error.status == 401) _unavailable = true;
      rethrow;
    }
  }

  String _profile(dynamic response, String field, [String? expected]) {
    final id = response is Json ? response[field] : null;
    if (id is! String || id.isEmpty || (expected != null && id != expected)) {
      throw const SessionRecoveryException(
        'El servidor no confirmó la misma sesión. Conservamos tu credencial para reintentar.',
      );
    }
    return id;
  }

  Future<String> _activate(String token, String profileId) async {
    final previous = await _read();
    final email = previous?['profile_id'] == profileId
        ? (previous?['account_email'] as String?)
        : null;
    await store.write(
      jsonEncode({
        'token': token,
        'profile_id': profileId,
        'notice_version': noticeVersion,
        'account_email': ?email,
      }),
    );
    _token = token;
    _profileId = profileId;
    _accountEmail = email;
    _unavailable = false;
    return token;
  }

  Future<String> _connect() async {
    if (_deletionBlocked) {
      throw const SessionRecoveryException('Borrado de perfil pendiente.');
    }
    if (_token != null) return _token!;
    var saved = await _read();
    if (_deletionBlocked) {
      throw const SessionRecoveryException('Borrado de perfil pendiente.');
    }
    if (saved?['account_change'] != null) {
      throw const SessionRecoveryException(
        'Completa el cambio de cuenta pendiente antes de sincronizar.',
      );
    }
    if (saved?['account_candidate'] != null) {
      throw const SessionRecoveryException(
        'Completa el inicio de cuenta pendiente antes de sincronizar.',
      );
    }
    if (saved?['revocation_pending'] == true) {
      await _completeRevocation(saved!);
      saved = await _read();
    }
    if (saved?['revoked'] == true) {
      _unavailable = true;
      throw const SessionRecoveryException(
        'Esta sesión fue cerrada. Los datos del servidor no se han borrado, pero sin otra credencial no podrás recuperarlos.',
      );
    }
    if (saved?['pending_rotation'] != null) return _recoverRotation(saved!);
    if (saved == null) {
      saved = {'token': newSessionToken(), 'notice_version': noticeVersion};
      await store.write(jsonEncode(saved));
    }
    final token = saved['token'] as String;
    final profileId = saved['profile_id'] as String?;
    if (profileId != null) {
      final profile = await transport.send('GET', 'sessions/me', token: token);
      return _activate(token, _profile(profile, 'id', profileId));
    }
    final created = await transport.send(
      'POST',
      'sessions/anonymous',
      body: {
        'privacy_notice_acknowledged': true,
        'privacy_notice_version': saved['notice_version'] ?? noticeVersion,
        'client_session_token': token,
      },
    );
    return _activate(token, _profile(created, 'profile_id'));
  }

  Future<void> registerAccount(String email, String password) =>
      _serial(() async {
        final token = await _checkedConnect();
        final account = await transport.send(
          'POST',
          'auth/register',
          token: token,
          body: {'email': email.trim(), 'password': password},
        ) as Json;
        final saved = (await _read())!;
        await store.write(
          jsonEncode({...saved, 'account_email': account['email']}),
        );
        _accountEmail = account['email'] as String;
        notifyListeners();
      });

  Future<String> _acceptAccount(String token, Json account, Json saved) async {
    final owner = _profile(account, 'profile_id');
    final email = account['email'] as String;
    if (saved['profile_id'] != null && saved['profile_id'] != owner) {
      await stopPendingWrites?.call();
      await stopFocusNotice?.call();
    }
    _token = null;
    // Keep the confirmed credential recoverable, but unusable by repositories
    // until cleanup and the new owner's queue have both completed.
    await store.write(
      jsonEncode({
        'token': token,
        'profile_id': owner,
        'notice_version': noticeVersion,
        'account_email': email,
        'account_change': {'previous_profile_id': saved['profile_id']},
      }),
    );
    _unavailable = false;
    return token;
  }

  Future<void> _confirmAccountChange(Json saved) async {
    final account = await transport.send(
      'GET',
      'auth/me',
      token: saved['token'] as String,
    );
    _profile(account, 'profile_id', saved['profile_id'] as String);
  }

  Future<Json?> _lookupLoginCandidate(String candidate) async {
    try {
      return await transport.send('GET', 'auth/me', token: candidate) as Json;
    } on ApiException catch (error) {
      if (error.status != 401) rethrow;
      return null;
    }
  }

  Future<void> _finishAccountChange() => _accountChange ??=
      _completeAccountChange().whenComplete(() => _accountChange = null);

  Future<void> _completeAccountChange() async {
    final saved = await _serial(_read);
    if (saved?['account_change'] == null) return;
    final owner = saved!['profile_id'] as String;
    final change = saved['account_change'] as Json;
    // These callbacks can await repositories which themselves await the session
    // lock. Keep that lock free; the durable marker blocks their API requests.
    if (change['previous_profile_id'] != owner) {
      await beforeAccountChange?.call();
    }
    await afterAccountLogin?.call(owner);
    await _serial(() async {
      final current = await _read();
      if (current?['token'] != saved['token'] ||
          current?['account_change'] == null) {
        throw const SessionRecoveryException(
          'La sesión cambió durante la recuperación de la cuenta.',
        );
      }
      await _activate(saved['token'] as String, owner);
    });
    notifyListeners();
  }

  Future<void> loginAccount(String email, String password) async {
    await _serial(() async {
      if (_deletionBlocked) {
        throw const SessionRecoveryException(
          'Primero completa el borrado pendiente.',
        );
      }
      final saved =
          await _read() ??
          {'token': newSessionToken(), 'notice_version': noticeVersion};
      final normalized = email.trim().toLowerCase();
      if (saved['account_change'] != null) {
        if (saved['account_email'] != normalized) {
          throw const SessionRecoveryException(
            'Primero recupera el cambio de cuenta pendiente.',
          );
        }
        await _confirmAccountChange(saved);
        return;
      }
      if (saved['account_candidate'] != null) {
        final candidate = saved['account_candidate'] as String;
        final account = await _lookupLoginCandidate(candidate);
        if (account != null) {
          if (saved['account_login_email'] != normalized) {
            throw const ApiException(
              409,
              'Primero recupera el inicio confirmado con el correo anterior.',
            );
          }
          await _acceptAccount(candidate, account, saved);
          return;
        }
        if (saved['account_login_email'] != normalized) {
          saved.remove('account_candidate');
          saved.remove('account_login_email');
        }
      }
      final candidate =
          saved['account_candidate'] as String? ?? newSessionToken();
      final pending = {
        ...saved,
        'account_candidate': candidate,
        'account_login_email': normalized,
      };
      await store.write(jsonEncode(pending));
      _token = null;
      Json account;
      try {
        account = await transport.send(
          'POST',
          'auth/login',
          body: {
            'email': normalized,
            'password': password,
            'client_session_token': candidate,
          },
        ) as Json;
      } on ApiException catch (error) {
        if ([401, 422].contains(error.status)) {
          // An earlier timed-out POST may have committed after the preflight.
          // Only an authoritative 401 for this stable token permits discarding it.
          final accepted = await _lookupLoginCandidate(candidate);
          if (accepted != null) {
            await _acceptAccount(candidate, accepted, pending);
            return;
          }
          await store.write(
            jsonEncode(
              {...saved}
                ..remove('account_candidate')
                ..remove('account_login_email'),
            ),
          );
        }
        if (error.status == 401) {
          throw const ApiException(401, 'Correo o contraseña incorrectos.');
        }
        rethrow;
      }
      await _acceptAccount(candidate, account, pending);
    });
    // Waiting for repositories/queue is safe only after releasing the session lock.
    await _finishAccountChange();
  }

  Future<void> logoutAccount() async {
    await revoke();
    await beforeAccountChange?.call();
    await startNew();
    _accountEmail = null;
    notifyListeners();
  }

  Future<void> rotate() => _serial(() async {
    final existing = await _read();
    if (existing?['pending_rotation'] != null) {
      await _recoverRotation(existing!);
      return;
    }
    await _checkedConnect();
    final saved = (await _read())!;
    final pending = {...saved, 'pending_rotation': newSessionToken()};
    await store.write(jsonEncode(pending));
    _token = null;
    await _recoverRotation(pending);
  });

  Future<String> _recoverRotation(Json saved) async {
    final next = saved['pending_rotation'] as String;
    final expected = saved['profile_id'] as String;
    try {
      final profile = await transport.send('GET', 'sessions/me', token: next);
      return await _activate(next, _profile(profile, 'id', expected));
    } on ApiException catch (error) {
      if (error.status != 401) rethrow;
    }
    try {
      final rotated = await transport.send(
        'POST',
        'sessions/me/rotate',
        token: saved['token'] as String,
        body: {'new_session_token': next},
      );
      return await _activate(next, _profile(rotated, 'profile_id', expected));
    } on ApiException catch (error) {
      if (error.status != 401) rethrow;
      // A previous request may have committed after the first recovery GET.
      final profile = await transport.send('GET', 'sessions/me', token: next);
      return _activate(next, _profile(profile, 'id', expected));
    }
  }

  Future<void> revoke() => _serial(() async {
    var saved = await _read();
    if (saved?['revoked'] == true) return;
    await stopPendingWrites?.call();
    try {
      await beforeRevoke?.call();
      await stopFocusNotice?.call();
      if (saved?['revocation_pending'] != true) {
        await _checkedConnect();
        saved = {...(await _read())!, 'revocation_pending': true};
        await store.write(jsonEncode(saved));
      }
      _token = null;
      await _completeRevocation(saved!);
    } finally {
      afterRevoke?.call();
    }
  });

  Future<void> _completeRevocation(Json saved) async {
    try {
      await transport.send(
        'DELETE',
        'sessions/me',
        token: saved['token'] as String,
      );
    } on ApiException catch (error) {
      if (error.status != 401) rethrow;
    }
    await store.write(
      jsonEncode({...saved, 'revocation_pending': false, 'revoked': true}),
    );
    _token = null;
    _unavailable = true;
    if (saved['revoked'] != true) notifyListeners();
  }

  void invalidate() {
    _token = null;
    _unavailable = true;
    notifyListeners();
  }

  /// Called only after explicit confirmation on the unavailable-session screen.
  Future<void> startNew() => _serial(() async {
    final saved = await _read();
    if (saved?['profile_deletion'] is Json) {
      throw const SessionRecoveryException(
        'Primero confirma el borrado pendiente.',
      );
    }
    if (saved?['account_change'] != null) {
      throw const SessionRecoveryException(
        'Primero recupera el cambio de cuenta pendiente.',
      );
    }
    if (!_unavailable) {
      throw StateError('The current credential must not be discarded.');
    }
    await store.delete();
    _token = null;
    _profileId = null;
    _accountEmail = null;
    _unavailable = false;
  });

  Future<Json> prepareProfileDeletion() => _serial(() async {
    final saved = await _read();
    if (saved == null ||
        saved['profile_id'] is! String ||
        saved['revoked'] == true ||
        saved['revocation_pending'] == true ||
        saved['pending_rotation'] != null ||
        saved['account_change'] != null ||
        saved['account_candidate'] != null) {
      throw const SessionRecoveryException(
        'Recupera una sesión válida antes de borrar el perfil.',
      );
    }
    final marker =
        saved['profile_deletion'] as Json? ??
        {
          'profile_id': saved['profile_id'],
          'recovery_key': newSessionToken(),
          'phase': 'requested',
        };
    final pending = {...saved, 'profile_deletion': marker};
    await store.write(jsonEncode(pending));
    _token = null;
    _deletionBlocked = true;
    return pending;
  });

  Future<void> forgetDeletedProfile({
    bool pendingWritesAlreadyStopped = false,
  }) => _serial(() async {
    if (!pendingWritesAlreadyStopped) await stopPendingWrites?.call();
    await store.delete();
    _token = null;
    _profileId = null;
    _accountEmail = null;
    _unavailable = false;
    _deletionBlocked = false;
    notifyListeners();
  });
}
