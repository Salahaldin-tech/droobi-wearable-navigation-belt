import 'lat_lon.dart';

/// A navigation trip that ended with a confirmed arrival.
///
/// Only trips where the navigation service reported an arrived state are
/// stored; stopped, cancelled or interrupted
/// trips never become a [CompletedTrip].
class CompletedTrip {
  const CompletedTrip({
    required this.id,
    required this.destinationName,
    required this.completedAt,
    this.campus = false,
    this.latitude,
    this.longitude,
  });

  /// Unique per navigation session; used to avoid storing the same trip
  /// twice.
  final String id;

  /// Name shown when the trip was taken (may be empty when the screen that
  /// opened navigation did not provide one).
  final String destinationName;

  /// Local date and time at which arrival was confirmed.
  final DateTime completedAt;

  /// True for University (campus) navigation.
  final bool campus;

  /// Destination point, used to navigate to the same place again.
  final double? latitude;
  final double? longitude;

  /// The destination, or null if this record has no usable coordinates.
  LatLon? get destination {
    final lat = latitude;
    final lon = longitude;
    if (lat == null || lon == null) return null;
    if (lat.abs() > 90 || lon.abs() > 180) return null;
    return LatLon(latitude: lat, longitude: lon);
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': destinationName,
        'completedAt': completedAt.toUtc().toIso8601String(),
        'campus': campus,
        if (latitude != null) 'lat': latitude,
        if (longitude != null) 'lon': longitude,
      };

  /// Returns null for malformed entries so one bad record cannot hide the
  /// rest of the history.
  static CompletedTrip? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final completedAt = DateTime.tryParse('${json['completedAt']}');
    if (id is! String || id.isEmpty || completedAt == null) return null;
    final name = json['name'];
    var lat = json['lat'];
    var lon = json['lon'];
    // Trips saved before coordinates were stored still carry them in their
    // id ("<session>@<lat>,<lon>").
    if (lat is! num || lon is! num) {
      final at = id.indexOf('@');
      final parts = at < 0 ? const <String>[] : id.substring(at + 1).split(',');
      if (parts.length == 2) {
        lat = double.tryParse(parts[0]);
        lon = double.tryParse(parts[1]);
      }
    }
    return CompletedTrip(
      id: id,
      destinationName: name is String ? name : '',
      completedAt: completedAt.toLocal(),
      campus: json['campus'] == true,
      latitude: lat is num ? lat.toDouble() : null,
      longitude: lon is num ? lon.toDouble() : null,
    );
  }
}
