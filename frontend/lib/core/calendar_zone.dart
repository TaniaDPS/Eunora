import 'package:timezone/data/latest.dart' as data;
import 'package:timezone/timezone.dart' as tz;

/// Calendar conversion for private local records; no HTTP is involved.
abstract final class CalendarZone {
  static bool _ready = false;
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
