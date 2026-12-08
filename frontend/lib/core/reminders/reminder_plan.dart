import 'package:timezone/timezone.dart' as tz;

import '../api/api_client.dart';
import '../calendar_zone.dart';

const reminderDefaults = <String, dynamic>{
  'agenda': true,
  'habits': true,
  'focus': true,
  'interventions': true,
  'postponed': true,
  'lead_minutes': 10,
};

/// Android may deliver an inexact alarm late; native delivery accepts this delay.
const reminderGrace = Duration(hours: 1);

/// Only identifiers and times cross the native channel. Never titles or notes.
/// Intervention history is deliberately ignored; only a fresh individual GET
/// can authorize an immediate intervention via LocalReminders.
///
/// [authorized] holds `key -> at_ms` from the last confirmed snapshot. A past
/// occurrence is kept only if it was already authorized at that same instant and
/// is still within [reminderGrace]; this preserves delayed alarms (and delivered
/// notifications) without backfilling occurrences that were never scheduled.
Json reminderPlan({
  required String owner,
  required DateTime now,
  required Json preferences,
  required Json choices,
  required List<Json> days,
  required List<Json> interventions,
  required List<Json> consents,
  List<Json> goals = const [],
  Json? focus,
  Map<String, int> authorized = const {},
}) {
  final zone = preferences['time_zone'] as String;
  CalendarZone.at(now, zone); // Initialize and validate the IANA database.
  final expires = now.toUtc().add(const Duration(hours: 24));
  int minute(String? value) {
    if (value == null) return -1;
    final parts = value.split(':');
    return int.parse(parts[0]) * 60 + int.parse(parts[1]);
  }

  final quietStart = minute(preferences['quiet_start'] as String?);
  final quietEnd = minute(preferences['quiet_end'] as String?);
  final paused = DateTime.tryParse(
    preferences['paused_until'] as String? ?? '',
  );

  final result = <String, Json>{};
  void add(String key, String kind, DateTime at) {
    if (!at.isAfter(now) &&
        (now.difference(at) >= reminderGrace ||
            authorized[key] != at.millisecondsSinceEpoch)) {
      return;
    }
    if (at.isAfter(expires)) return;
    result[key] = {
      'key': key,
      'kind': kind,
      'at_ms': at.millisecondsSinceEpoch,
    };
  }

  DateTime? wall(Json row, String date, String field) {
    final clock = row[field] as String?;
    if (clock == null) return null;
    final wall = DateTime.parse('${date}T${clock}Z');
    final name = row['time_zone'] as String;
    final location = name == 'UTC' || name == 'Etc/UTC'
        ? tz.UTC
        : tz.getLocation(name);
    // Do not invent an occurrence in a DST gap or choose an ambiguous fold.
    final candidates = <DateTime>[];
    for (final offset in location.zones.map((z) => z.offset).toSet()) {
      final candidate = tz.TZDateTime.from(
        DateTime.fromMicrosecondsSinceEpoch(
          wall.microsecondsSinceEpoch - offset.inMicroseconds,
          isUtc: true,
        ),
        location,
      );
      if (DateTime.utc(
            candidate.year,
            candidate.month,
            candidate.day,
            candidate.hour,
            candidate.minute,
            candidate.second,
            candidate.millisecond,
            candidate.microsecond,
          ) ==
          wall) {
        candidates.add(candidate.toUtc());
      }
    }
    return candidates.length == 1 ? candidates.single : null;
  }

  final daily = (choices['daily_reminder_draft'] as Map?)
      ?.cast<String, dynamic>();

  bool pendingHabit(Json habit) {
    if (habit['is_active'] == false ||
        habit['archived_at'] != null ||
        habit['completed_on_date'] == true) {
      return false;
    }

    if (habit['frequency_type'] == 'times_per_week') {
      final completed = (habit['completed_this_week'] as num?) ?? 0;
      final target = (habit['target_this_week'] as num?) ?? 0;
      return target > 0 && completed < target;
    }

    return true;
  }

  final hasPendingGoals = goals.any(
    (goal) => goal['completed_at'] == null && goal['archived_at'] == null,
  );

  if (preferences['notifications_enabled'] == true) {
    for (final day in days) {
      if (choices['agenda'] == true) {
        for (final row
            in (day['scheduled_items'] as List? ?? []).cast<Json>()) {
          if (row['completed_at'] != null ||
              row['archived_at'] != null ||
              (row['task'] as Json?)?['completed_at'] != null ||
              (row['task'] as Json?)?['archived_at'] != null) {
            continue;
          }
          final at = wall(row, row['scheduled_date'] as String, 'start_time');
          if (at == null) continue;
          final lead = at.subtract(
            Duration(minutes: choices['lead_minutes'] as int),
          );
          add(
            'agenda:${row['id']}:${at.millisecondsSinceEpoch}',
            'agenda',
            lead,
          );
        }
      }
      if (daily != null) {
        final date = day['date'] as String;
        final habits = [
          ...(day['scheduled_habits'] as List? ?? const []),
          ...(day['unscheduled_habits'] as List? ?? const []),
          ...(day['flexible_habits'] as List? ?? const []),
        ].cast<Json>();

        if (daily['habits_enabled'] == true && habits.any(pendingHabit)) {
          final at = wall(
            {'clock': daily['habits_time'] ?? '20:00', 'time_zone': zone},
            date,
            'clock',
          );
          if (at != null) {
            add('daily-habits:$date', 'habit', at);
          }
        }

        if (daily['goals_enabled'] == true && hasPendingGoals) {
          final at = wall(
            {'clock': daily['goals_time'] ?? '19:00', 'time_zone': zone},
            date,
            'clock',
          );
          if (at != null) {
            add('daily-goals:$date', 'goal', at);
          }
        }
      }

      if (daily == null && choices['habits'] == true) {
        for (final row
            in (day['scheduled_habits'] as List? ?? []).cast<Json>()) {
          if (row['completed_on_date'] == true ||
              row['is_active'] == false ||
              row['archived_at'] != null) {
            continue;
          }
          final at = wall(row, day['date'] as String, 'scheduled_time');
          if (at != null) add('habit:${row['id']}:${day['date']}', 'habit', at);
        }
      }
    }
    if (choices['focus'] == true && focus != null) {
      add(
        focus['key'] as String,
        focus['kind'] as String,
        DateTime.fromMillisecondsSinceEpoch(focus['at_ms'] as int, isUtc: true),
      );
    }
  }
  final items = result.values.toList()
    ..sort((a, b) {
      final byTime = (a['at_ms'] as int).compareTo(b['at_ms'] as int);
      return byTime != 0
          ? byTime
          : (a['key'] as String).compareTo(b['key'] as String);
    });
  return {
    'owner': owner,
    'expires_ms': expires.millisecondsSinceEpoch,
    'zone': zone,
    'quiet_start': quietStart,
    'quiet_end': quietEnd,
    'paused_until_ms': paused?.millisecondsSinceEpoch ?? 0,
    'max_interventions_per_24_hours': preferences['max_per_24_hours'],
    'items': items.take(180).toList(),
  };
}
