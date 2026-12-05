import 'package:timezone/data/latest.dart' as data;
import 'package:timezone/timezone.dart' as tz;

/// Calendar conversion for private local records; no HTTP is involved.
abstract final class CalendarZone {
  static bool _ready = false;

  /// A civil date, not an instant. Keep the date components when sending
  /// calendar dates to the API, even if the device uses a different zone.
  static DateTime dateAt(DateTime instant, String zone) {
    final local = at(instant, zone);
    return DateTime(local.year, local.month, local.day);
  }

  static DateTime at(DateTime instant, String zone) {
    if (!_ready) {
      data.initializeTimeZones();
      _ready = true;
    }
    return tz.TZDateTime.from(
      instant,
      zone == 'UTC' || zone == 'Etc/UTC' ? tz.UTC : tz.getLocation(zone),
    );
  }
}
