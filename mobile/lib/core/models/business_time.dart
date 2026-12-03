import 'package:inventario_comercial/core/models/business.dart';
import 'package:timezone/data/latest_all.dart' as data;
import 'package:timezone/timezone.dart' as tz;

final _locations = _loadLocations();

Map<String, tz.Location> _loadLocations() {
  data.initializeTimeZones();
  return tz.timeZoneDatabase.locations;
}

bool isBusinessTimeZone(String zone) =>
    zone == 'UTC' || _locations.containsKey(zone);

tz.Location businessLocation(String? zone) {
  if (zone == 'UTC') return tz.UTC;
  return _locations[zone] ?? _locations[Business.defaultTimeZone]!;
}

/// Converts a selected calendar date to a UTC boundary for the sales API.
DateTime? businessDateBoundary(
  DateTime? date,
  tz.Location location, {
  bool nextDay = false,
}) {
  if (date == null) return null;
  return tz.TZDateTime(
    location,
    date.year,
    date.month,
    date.day + (nextDay ? 1 : 0),
  ).toUtc();
}
