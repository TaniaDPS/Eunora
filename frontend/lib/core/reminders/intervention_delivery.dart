import '../../features/intentions/domain/intention_catalog.dart';
import '../api/api_client.dart';
import '../api/local_content.dart' show isServerId;

/// An individual Android GET, not history or the metric POST, grants delivery.
/// The native clock was sampled before that GET (including network latency).
Json? interventionDeliveryItem(
  Json row, {
  required String id,
  required int startedElapsedMs,
  required int startedWallMs,
  Json? guidingIntention,
}) {
  final delivery = row['delivery'];
  if (row['id'] != id ||
      !isServerId(id) ||
      delivery is! Map ||
      delivery['contract_version'] != 'intervention-delivery-v1' ||
      delivery['channel'] != 'android' ||
      !['pending', 'postponed'].contains(row['status'])) {
    return null;
  }
  DateTime? parse(Object? value) =>
      value is String ? DateTime.tryParse(value)?.toUtc() : null;
  final checked = parse(delivery['checked_at']);
  final expires = parse(delivery['expires_at']);
  final postponed = row['status'] == 'postponed';
  final due = parse(row[postponed ? 'postponed_until' : 'generated_at']);
  if (checked == null ||
      expires == null ||
      due == null ||
      due.isAfter(checked)) {
    return null;
  }
  final lifetime = expires.difference(checked).inMilliseconds;
  if (lifetime <= 0 || lifetime > 60000) return null;
  final key = 'intervention:$id:${due.millisecondsSinceEpoch}';
  if (delivery['occurrence_key'] != key) return null;
  return {
    'key': key,
    'kind': postponed ? 'postponed' : 'intervention',
    'at_ms': due.millisecondsSinceEpoch,
    'intervention_id': id,
    'notification_copy': interventionNotificationCopy(row, guidingIntention),
    if (row['strategy_name'] == 'user_requested') 'user_requested': true,
    'notification_reason': switch (row['reason_code']) {
      'recreational_daily_limit_reached' => 'recreational_limit',
      'rest_usage_minimum_reached' => 'rest_period',
      _ => 'generic',
    },
    'delivery_deadline_elapsed_ms': startedElapsedMs + lifetime,
    'delivery_clock_offset_ms': startedWallMs - startedElapsedMs,
  };
}

/// Only public catalog identifiers cross the native bridge. Never forward the
/// user's custom statement, observed app, backend message or explanation.
String interventionNotificationCopy(Json row, Json? guiding) {
  final reason = row['reason_code'];
  if (row['strategy_name'] == 'user_requested' &&
      reason is String &&
      reason.startsWith('user_requested:')) {
    final key = reason.substring('user_requested:'.length);
    return intentionPresetKeys.values.any((keys) => keys.contains(key))
        ? key
        : 'generic';
  }
  final requiredArea = switch (reason) {
    'recreational_daily_limit_reached' => 'social_media',
    'rest_usage_minimum_reached' => 'rest',
    _ => null,
  };
  final area = guiding?['area'];
  if (area is! String ||
      !intentionApiAreas.containsValue(area) ||
      (requiredArea != null && area != requiredArea)) {
    return requiredArea ?? 'generic';
  }
  final category = intentionApiAreas.entries
      .firstWhere((entry) => entry.value == area)
      .key;
  final key = guiding?['statement_key'];
  if (guiding?['statement_kind'] == 'preset' &&
      key is String &&
      intentionPresetKeys[category]!.contains(key)) {
    return key;
  }
  return area;
}
