import 'package:eunora/features/analytics/domain/analytics_calendar.dart';
import 'package:eunora/core/calendar_zone.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ANA03 readable labels for full calendar periods and custom dates', () {
    final today = DateTime.utc(2026, 12, 7);
    expect(
      AnalyticsCalendar.periodLabel('today', today, today),
      '7 de diciembre de 2026',
    );
    expect(
      AnalyticsCalendar.periodLabel('week', today, today),
      '7 al 13 de diciembre de 2026',
    );
    expect(
      AnalyticsCalendar.periodLabel('month', DateTime.utc(2026, 12), today),
      'Diciembre de 2026',
    );
    final crossing = DateTime.utc(2026, 12, 28);
    expect(
      AnalyticsCalendar.periodLabel('week', crossing, crossing),
      '28 dic. 2026 – 3 ene. 2027',
    );
    expect(
      AnalyticsCalendar.periodLabel(
        'custom',
        DateTime.utc(2026, 11, 25),
        DateTime.utc(2026, 12, 1),
      ),
      '25 nov. – 1 dic. 2026',
    );
    expect(
      AnalyticsCalendar.periodLabel('custom', today, today),
      '7 de diciembre de 2026',
    );
  });
  test('ANA03 local Monday, Sunday and midnight rollover in Santiago', () {
    final before = CalendarZone.at(
      DateTime.utc(2026, 12, 7, 2, 59),
      'America/Santiago',
    );
    final after = CalendarZone.at(
      DateTime.utc(2026, 12, 7, 3),
      'America/Santiago',
    );
    expect(AnalyticsCalendar.key(before), '2026-12-06');
    expect(AnalyticsCalendar.key(after), '2026-12-07');
    expect(
      AnalyticsCalendar.key(AnalyticsCalendar.monday(before)),
      '2026-11-30',
    );
    expect(
      AnalyticsCalendar.key(AnalyticsCalendar.monday(after)),
      '2026-12-07',
    );
    expect(
      AnalyticsCalendar.range(
        AnalyticsCalendar.monday(after),
        AnalyticsCalendar.add(AnalyticsCalendar.monday(after), 6),
      ),
      '7 dic. – 13 dic. 2026',
    );
  });
  test('ANA03 28, 29, 30 and 31 days without phantom weeks', () {
    for (final (year, month, days, weeks) in [
      (2026, 2, 28, 4),
      (2028, 2, 29, 5),
      (2026, 4, 30, 5),
      (2026, 12, 31, 5),
    ]) {
      final date = DateTime.utc(year, month, 1);
      final last = AnalyticsCalendar.monthEnd(date);
      final groups = AnalyticsCalendar.groups(date, last);
      expect(last.day, days);
      expect(groups.length, weeks);
      expect(groups.last.last, last);
      expect(
        groups.fold<int>(
          0,
          (total, g) => total + AnalyticsCalendar.count(g.first, g.last),
        ),
        days,
      );
    }
  });
  test('ANA03 custom calendar range spans month and year boundaries', () {
    final first = DateTime.utc(2026, 12, 28);
    final last = DateTime.utc(2027, 1, 3);
    expect(AnalyticsCalendar.count(first, last), 7);
    expect(AnalyticsCalendar.range(first, last), '28 dic. 2026 – 3 ene. 2027');
    expect(AnalyticsCalendar.groups(first, last, size: 1).length, 7);
  });
}
