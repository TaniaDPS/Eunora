/// Calendar dates are represented in UTC only as date keys, never as instants.
/// This avoids 23/25-hour DST days affecting date arithmetic.
abstract final class AnalyticsCalendar {
  static const months = [
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre',
  ];
  static const shortMonths = [
    'ene.',
    'feb.',
    'mar.',
    'abr.',
    'may.',
    'jun.',
    'jul.',
    'ago.',
    'sept.',
    'oct.',
    'nov.',
    'dic.',
  ];
  static DateTime date(DateTime d) => DateTime.utc(d.year, d.month, d.day);
  static DateTime add(DateTime d, int days) =>
      DateTime.utc(d.year, d.month, d.day + days);
  static DateTime monday(DateTime d) => add(d, 1 - d.weekday);
  static DateTime monthStart(DateTime d) => DateTime.utc(d.year, d.month);
  static DateTime monthEnd(DateTime d) => DateTime.utc(d.year, d.month + 1, 0);
  static int count(DateTime first, DateTime last) =>
      date(last).difference(date(first)).inDays + 1;
  static String key(DateTime d) => date(d).toIso8601String().substring(0, 10);
  static String short(DateTime d) => '${d.day} ${shortMonths[d.month - 1]}';
  static String month(DateTime d) => '${months[d.month - 1]} de ${d.year}';
  static String range(DateTime first, DateTime last) {
    if (date(first) == date(last)) return '${first.day} de ${month(first)}';
    if (first.year != last.year) {
      return '${short(first)} ${first.year} – ${short(last)} ${last.year}';
    }
    return '${short(first)} – ${short(last)} ${last.year}';
  }

  /// Visible calendar interval, independent of how much data is available.
  /// A report can end today even when the chart covers a full week/month.
  static String periodLabel(String period, DateTime first, DateTime last) {
    switch (period) {
      case 'today':
        return '${first.day} de ${month(first)}';
      case 'month':
        final label = month(first);
        return '${label[0].toUpperCase()}${label.substring(1)}';
      case 'week':
        return _displayRange(first, add(first, 6));
      default:
        return _displayRange(first, last);
    }
  }

  static String _displayRange(DateTime first, DateTime last) {
    if (date(first) == date(last)) return range(first, last);
    if (first.year == last.year && first.month == last.month) {
      return '${first.day} al ${last.day} de ${month(last)}';
    }
    return range(first, last);
  }

  static List<({DateTime first, DateTime last})> groups(
    DateTime first,
    DateTime last, {
    int size = 7,
  }) => [
    for (var offset = 0; offset < count(first, last); offset += size)
      (
        first: add(first, offset),
        last: add(
          first,
          offset + size - 1 < count(first, last)
              ? offset + size - 1
              : count(first, last) - 1,
        ),
      ),
  ];
}
