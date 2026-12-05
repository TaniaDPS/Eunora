import 'package:eunora/core/calendar_zone.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Santiago calendar date differs from UTC before local midnight', () {
    final instant = DateTime.utc(2026, 12, 5, 0, 30);
    expect(
      CalendarZone.dateAt(instant, 'America/Santiago'),
      DateTime(2026, 12, 4),
    );
    expect(CalendarZone.dateAt(instant, 'UTC'), DateTime(2026, 12, 5));
  });

  test('Santiago calendar follows its local midnight and winter offset', () {
    expect(
      CalendarZone.dateAt(DateTime.utc(2026, 12, 5, 3), 'America/Santiago'),
      DateTime(2026, 12, 5),
    );
    expect(
      CalendarZone.dateAt(DateTime.utc(2026, 7, 5, 3, 30), 'America/Santiago'),
      DateTime(2026, 7, 4),
    );
  });
}
