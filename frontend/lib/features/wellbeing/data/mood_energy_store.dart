import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/api_settings.dart';
import '../../../core/config/app_config.dart';
import '../../../core/calendar_zone.dart';

import '../domain/wellbeing_data.dart';

/// Valoraciones ingresadas por la persona. No son registros de demostración.
/// La nota permanece local incluso al compartir las valoraciones numéricas.
class MoodEnergyEntry {
  const MoodEnergyEntry({
    required this.recordedAt,
    required this.mood,
    required this.energy,
    this.note,
    this.id,
    this.timeZone = AppConfig.timeZone,
    this.pending = false,
    this.synced = false,
    this.remotePossible = false,
    this.consentEventAt,
    this.consentNoticeVersion,
  });

  final DateTime recordedAt;
  final int mood;
  final int energy;
  final String? note;
  final String? id;
  final String timeZone;
  final bool pending;
  final bool synced;
  final bool remotePossible;
  final String? consentEventAt;
  final String? consentNoticeVersion;

  Json toJson() => {
    'id': id,
    'recorded_at': recordedAt.toUtc().toIso8601String(),
    'time_zone': timeZone,
    'mood': mood,
    'energy': energy,
    'note': note,
    'pending': pending,
    'synced': synced,
    'remote_possible': remotePossible,
    'consent_event_at': consentEventAt,
    'consent_notice_version': consentNoticeVersion,
  };

  Json get wire => {
    'recorded_at': recordedAt.toUtc().toIso8601String(),
    'time_zone': timeZone,
    'mood': mood,
    'energy': energy,
  };

  Json get sharingWire => {
    ...wire,
    'consent_event_at': consentEventAt,
    'consent_notice_version': consentNoticeVersion,
  };

  factory MoodEnergyEntry.fromJson(Json row) => MoodEnergyEntry(
    id: row['id'] as String,
    recordedAt: DateTime.parse(row['recorded_at'] as String).toLocal(),
    timeZone: row['time_zone'] as String,
    mood: row['mood'] as int,
    energy: row['energy'] as int,
    note: row['note'] as String?,
    pending: row['pending'] == true,
    synced: row['synced'] == true,
    remotePossible: row['remote_possible'] == true,
    consentEventAt: row['consent_event_at'] as String?,
    consentNoticeVersion: row['consent_notice_version'] as String?,
  );

  MoodEnergyEntry withStatus({
    required bool pending,
    required bool synced,
    String? consentEventAt,
    String? consentNoticeVersion,
  }) => MoodEnergyEntry(
    id: id,
    recordedAt: recordedAt,
    timeZone: timeZone,
    mood: mood,
    energy: energy,
    note: note,
    pending: pending,
    synced: synced,
    remotePossible: remotePossible,
    consentEventAt: consentEventAt ?? this.consentEventAt,
    consentNoticeVersion: consentNoticeVersion ?? this.consentNoticeVersion,
  );
}

/// Fuente compartida y observable para Inicio y Analítica.
class MoodEnergyStore extends ChangeNotifier {
  MoodEnergyStore({this.api, this.persistenceKey});
  final ApiClient? api;
  final String? persistenceKey;
  String? _scope;
  Future<void> _tail = Future.value();
  final Set<String> _deleting = {};
  String? syncMessage;
  bool _syncFailed = false;
  bool get hasSyncError => _syncFailed;
  bool get hasPendingSync =>
      _deleting.isNotEmpty || _entries.any((entry) => entry.pending);
  String? analyticsMessage;
  String calendarTimeZone = AppConfig.timeZone;
  DateTime localTime(DateTime instant) => persistent
      ? CalendarZone.at(instant, calendarTimeZone)
      : instant.toLocal();
  DateTime get calendarNow => localTime(DateTime.now());
  bool get persistent => api != null || persistenceKey != null;

  Future<T> _serial<T>(Future<T> Function() action) {
    if (!persistent) return action();
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<String?> _key() async {
    if (api == null) return persistenceKey;
    final profile = await api!.sessions.localProfileId();
    if (profile == null || api!.sessions.canStartNew) {
      throw const ApiException(
        401,
        'Recupera tu sesión para ver tus registros.',
      );
    }
    return 'eunora.wellbeing.${api!.transport.baseUrl}.$profile';
  }

  Future<void> _load() async {
    if (!persistent) return;
    final key = await _key();
    if (_scope != key) {
      _entries.clear();
      _deleting.clear();
      _scope = key;
      _syncFailed = false;
      syncMessage = null;
      calendarTimeZone = AppConfig.timeZone;
    }
    if (key == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(key);
    if (raw == null) return;
    final value = jsonDecode(raw) as Json;
    calendarTimeZone =
        value['calendar_time_zone'] as String? ?? AppConfig.timeZone;
    _entries
      ..clear()
      ..addAll(
        (value['entries'] as List).map(
          (e) => MoodEnergyEntry.fromJson(e as Json),
        ),
      );
    _deleting
      ..clear()
      ..addAll((value['deleting'] as List).cast<String>());
    _entries.sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
  }

  Future<void> _persist() async {
    if (_scope == null) return;
    if (await _key() != _scope) {
      throw const SessionRecoveryException('El perfil cambió.');
    }
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(
      _scope!,
      jsonEncode({
        'version': 1,
        'calendar_time_zone': calendarTimeZone,
        'entries': _entries.map((e) => e.toJson()).toList(),
        'deleting': _deleting.toList(),
      }),
    )) {
      throw StateError('No pudimos guardar tus registros en este dispositivo.');
    }
  }

  Future<void> load() => _serial(() async {
    await _load();
  });

  Future<void> useCalendarZone(String zone) => _serial(() async {
    await _load();
    CalendarZone.at(DateTime.now(), zone);
    calendarTimeZone = zone;
    await _persist();
  });

  Future<Json?> sharingNotice({String? expectedProfileId}) async {
    if (api == null) return null;
    return (await ApiSettings(api!)
            .consents(expectedProfileId: expectedProfileId))
        .singleWhere((s) => s['consent_type'] == 'wellbeing_history');
  }

  Future<bool> _revocationPending() async =>
      await api?.operations?.consentRevocationPending('wellbeing_history') ??
      false;

  bool _captureAuthorized(MoodEnergyEntry entry, Json? consent) {
    final grant = consent?['occurred_at'];
    final at = grant is String ? DateTime.tryParse(grant) : null;
    return consent?['is_active'] == true &&
        consent?['is_current'] == true &&
        consent?['notice_version'] == consent?['required_notice_version'] &&
        consent?['notice_version'] ==
            ApiSettings.onboardingConsentVersions['wellbeing_history'] &&
        at != null &&
        !at.isAfter(entry.recordedAt);
  }

  Future<void> retrySync() => _serial(() async {
    await _load();
    await _sync();
    notifyListeners();
  });

  Future<void> _sync() async {
    _syncFailed = false;
    if (api == null) return;
    try {
      final profile = await _sharingProfile();
      // Deletion remains possible after revocation; it never resends values.
      for (final id in _deleting.toList()) {
        await api!.request(
          'DELETE',
          'wellbeing-check-ins/$id',
          expectedProfileId: profile,
        );
        _deleting.remove(id);
        await _persist();
      }
      final consent = await _revocationPending()
          ? null
          : await sharingNotice(expectedProfileId: profile);
      if (consent?['is_active'] != true || consent?['is_current'] != true) {
        for (var i = 0; i < _entries.length; i++) {
          final entry = _entries[i];
          if (entry.pending) {
            _entries[i] = entry.withStatus(pending: false, synced: false);
          }
        }
        await _persist();
        syncMessage =
            'Sin consentimiento vigente: los registros permanecen locales.';
        return;
      }
      var authorizationDenied = false;
      for (var i = 0; i < _entries.length; i++) {
        final entry = _entries[i];
        if (!entry.pending) continue;
        final grant = consent?['occurred_at'] as String?;
        if (await _revocationPending() ||
            !_captureAuthorized(entry, consent) ||
            grant == null ||
            DateTime.tryParse(entry.consentEventAt ?? '') !=
                DateTime.tryParse(grant) ||
            entry.consentNoticeVersion == null ||
            entry.consentNoticeVersion != consent?['notice_version'] ||
            entry.consentNoticeVersion != consent?['required_notice_version']) {
          authorizationDenied = true;
          _entries[i] = entry.withStatus(pending: false, synced: false);
          await _persist();
          continue;
        }
        final Json row;
        try {
          row = await api!.request(
            'PUT',
            'wellbeing-check-ins/${entry.id}',
            body: entry.sharingWire,
            expectedProfileId: profile,
          ) as Json;
        } on ApiException catch (error) {
          if (error.code != 'wellbeing_consent_required') rethrow;
          // Revoked or replaced after our GET, before the server's owner lock.
          // Never attach a new grant to this pending record.
          authorizationDenied = true;
          _entries[i] = entry.withStatus(pending: false, synced: false);
          await _persist();
          continue;
        }
        if (row['id'] != entry.id ||
            entry.wire.entries.any(
              (e) => e.key == 'recorded_at'
                  ? DateTime.parse(row[e.key] as String) !=
                        entry.recordedAt.toUtc()
                  : row[e.key] != e.value,
            )) {
          throw const FormatException(
            'La confirmación del servidor no coincide.',
          );
        }
        _entries[i] = entry.withStatus(pending: false, synced: true);
        await _persist();
      }
      syncMessage = authorizationDenied
          ? 'Los registros sin autorización vigente permanecen locales.'
          : 'Sincronización confirmada. Las notas siguen en este dispositivo.';
    } catch (error) {
      _syncFailed = true;
      syncMessage =
          'Guardado en este dispositivo. Sincronización pendiente; reintenta. $error';
    }
  }

  Future<void> refreshHistory() => _serial(() async {
    await _load();
    if (api != null) {
      final profile = await api!.sessions.localProfileId();
      final rows = <Json>[];
      var offset = 0;
      while (true) {
        final page = (await api!.request(
          'GET',
          'wellbeing-check-ins?limit=100&offset=$offset',
          expectedProfileId: profile,
        ) as List).cast<Json>();
        rows.addAll(page);
        if (page.length < 100) break;
        offset += page.length;
      }
      for (final row in rows) {
        if (_deleting.contains(row['id']) ||
            _entries.any((e) => e.id == row['id'])) {
          continue;
        }
        _entries.add(MoodEnergyEntry.fromJson({...row, 'synced': true}));
      }
      _entries.sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
      await _persist();
    }
    // Caller reloads its own view; avoid listener -> load recursion.
  });

  Future<void> remove(String id) => _serial(() async {
    await _load();
    final row = _entries.where((e) => e.id == id).firstOrNull;
    if (row == null) return;
    if (api != null && (row.synced || row.pending || row.remotePossible)) {
      _deleting.add(id);
    }
    _entries.removeWhere((e) => e.id == id);
    await _persist();
    await _sync();
    notifyListeners();
  });

  Future<String> exportJson({bool includeNotes = false}) => _serial(() async {
    await _load();
    return jsonEncode({
      'schema_version': 'wellbeing-local-v1',
      'check_ins': [
        for (final e in _entries)
          {'id': e.id, ...e.wire, if (includeNotes) 'note': e.note},
      ],
    });
  });

  static final MoodEnergyStore shared = MoodEnergyStore();

  final List<MoodEnergyEntry> _entries = <MoodEnergyEntry>[];

  Future<void> forgetLocalState() async {
    await _tail;
    _entries.clear();
    _deleting.clear();
    _scope = null;
    syncMessage = null;
    _syncFailed = false;
    analyticsMessage = null;
    notifyListeners();
  }

  List<MoodEnergyEntry> get entries => List.unmodifiable(_entries);
  MoodEnergyEntry? get latest => _entries.isEmpty ? null : _entries.last;

  static String moodLabel(int value) => switch (value) {
    1 => 'Muy mal',
    2 => 'Mal',
    3 => 'Regular',
    4 => 'Bien',
    5 => 'Muy bien',
    _ => 'Sin registro',
  };

  static String energyLabel(int value) => switch (value) {
    1 => 'Muy baja',
    2 => 'Baja',
    3 => 'Media',
    4 => 'Alta',
    5 => 'Muy alta',
    _ => 'Sin registro',
  };

  /// The current owner must still match the loaded local partition.
  Future<String> _sharingProfile() async {
    final profile = await api!.sessions.localProfileId();
    if (profile == null ||
        api!.sessions.canStartNew ||
        _scope != 'eunora.wellbeing.${api!.transport.baseUrl}.$profile') {
      throw const SessionRecoveryException('El perfil cambió.');
    }
    return profile;
  }

  /// Persist locally first. Only an existing, current consent authorizes
  /// sharing this new record. Saving never grants or renews consent.
  Future<void> save({
    required int mood,
    required int energy,
    String? note,
    DateTime? recordedAt,
  }) {
    // Freeze capture time before any asynchronous work or queued operation.
    final capturedAt = recordedAt ?? DateTime.now();
    return _serial(() async {
      if (mood < 1 || mood > 5 || energy < 1 || energy > 5) {
        throw ArgumentError('Ánimo y energía deben estar entre 1 y 5.');
      }
      await _load();
      final entry = MoodEnergyEntry(
        id: newClientId(),
        recordedAt: capturedAt,
        mood: mood,
        energy: energy,
        note: note?.trim().isEmpty == true ? null : note?.trim(),
      );
      _entries.add(entry);
      try {
        await _persist();
      } catch (_) {
        _entries.remove(entry);
        rethrow;
      }
      syncMessage = 'Guardado solo en este dispositivo.';
      if (api != null) {
        try {
          final profile = await _sharingProfile();
          final consent = await sharingNotice(expectedProfileId: profile);
          final grant = consent?['occurred_at'];
          final version = consent?['notice_version'];
          if (!await _revocationPending() &&
              _captureAuthorized(entry, consent) &&
              version is String &&
              grant is String) {
            final index = _entries.indexOf(entry);
            _entries[index] = MoodEnergyEntry(
              id: entry.id,
              recordedAt: entry.recordedAt,
              timeZone: entry.timeZone,
              mood: entry.mood,
              energy: entry.energy,
              note: entry.note,
              pending: true,
              remotePossible: true,
              consentEventAt: grant,
              consentNoticeVersion: version,
            );
            try {
              // Persist the exact grant before attempting any upload.
              await _persist();
            } catch (_) {
              _entries[index] = entry;
              rethrow;
            }
            await _sync();
          }
        } catch (_) {
          // If the authorization could not be checked, keep the entry local.
          // A later grant must not silently authorize this earlier entry.
          syncMessage = 'Registro guardado en el dispositivo. No pudimos comprobar tu autorización para compartir.';
        }
      }
      notifyListeners();
    });
  }

  /// Convierte las valoraciones reales en datos de gráfico sin inventar
  /// minutos de foco ni otras métricas. Conserva los datos base por separado.
  Future<List<WellbeingRecord>> mergedWith(WellbeingRepository base) async {
    if (persistent) await load();
    List<WellbeingRecord> current;
    try {
      current = await base.loadRecords();
      analyticsMessage = null;
    } catch (_) {
      if (_entries.isEmpty) rethrow;
      current = const [];
      analyticsMessage = 'No pudimos cargar la analítica remota. Se muestran tus registros locales.';
    }
    final timestamps = _entries.map((entry) => entry.recordedAt).toSet();
    return [
      ...current.where((record) => !timestamps.contains(record.recordedAt)),
      ..._entries.map(
        (entry) => WellbeingRecord(
          day: DateTime(
            localTime(entry.recordedAt).year,
            localTime(entry.recordedAt).month,
            localTime(entry.recordedAt).day,
          ),
          recordedAt: entry.recordedAt,
          mood: entry.mood,
          energy: entry.energy,
        ),
      ),
    ];
  }
}

class MoodEnergyWellbeingRepository implements WellbeingRepository {
  const MoodEnergyWellbeingRepository({
    required this.base,
    required this.store,
  });

  final WellbeingRepository base;
  final MoodEnergyStore store;

  @override
  Future<List<WellbeingRecord>> loadRecords() => store.mergedWith(base);
}
