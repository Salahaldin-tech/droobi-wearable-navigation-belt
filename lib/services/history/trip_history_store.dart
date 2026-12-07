import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../models/completed_trip.dart';

/// Local, on-device storage for completed trips (survives app restarts).
/// History is kept per signed-in account, so another account on the same
/// phone does not see it.
class TripHistoryStore {
  const TripHistoryStore();

  /// Oldest entries are dropped beyond this many trips.
  static const int maxEntries = 300;

  static String keyFor(String accountId) => 'trip_history_v1_$accountId';

  /// Trips for [accountId], newest first.
  Future<List<CompletedTrip>> load(String accountId) async {
    final prefs = await SharedPreferences.getInstance();
    return _decode(prefs.getString(keyFor(accountId)));
  }

  /// Adds [trip] unless a trip with the same id is already stored.
  /// Returns the updated list, newest first.
  Future<List<CompletedTrip>> add(String accountId, CompletedTrip trip) async {
    final prefs = await SharedPreferences.getInstance();
    final trips = _decode(prefs.getString(keyFor(accountId)));
    if (trips.any((t) => t.id == trip.id)) return trips;

    final updated = [trip, ...trips]
      ..sort((a, b) => b.completedAt.compareTo(a.completedAt));
    final kept = updated.length > maxEntries
        ? updated.sublist(0, maxEntries)
        : updated;
    await prefs.setString(
      keyFor(accountId),
      jsonEncode([for (final t in kept) t.toJson()]),
    );
    return kept;
  }

  /// Deletes the trip with [tripId]. Returns the updated list.
  Future<List<CompletedTrip>> remove(String accountId, String tripId) async {
    final prefs = await SharedPreferences.getInstance();
    final trips = _decode(prefs.getString(keyFor(accountId)))
      ..removeWhere((t) => t.id == tripId);
    await prefs.setString(
      keyFor(accountId),
      jsonEncode([for (final t in trips) t.toJson()]),
    );
    return trips;
  }

  /// Deletes every trip of [accountId].
  Future<void> clear(String accountId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(keyFor(accountId));
  }

  List<CompletedTrip> _decode(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return [];
      final trips = <CompletedTrip>[];
      final seen = <String>{};
      for (final item in list) {
        final trip = CompletedTrip.fromJson(item);
        if (trip != null && seen.add(trip.id)) trips.add(trip);
      }
      trips.sort((a, b) => b.completedAt.compareTo(a.completedAt));
      return trips;
    } on FormatException {
      return [];
    }
  }
}
