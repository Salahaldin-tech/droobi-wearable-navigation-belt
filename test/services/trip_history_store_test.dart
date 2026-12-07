import 'package:droobi/models/completed_trip.dart';
import 'package:droobi/services/history/trip_history_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

CompletedTrip _trip(String id, DateTime at, {String name = 'Gate 3'}) =>
    CompletedTrip(id: id, destinationName: name, completedAt: at);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('empty when nothing was saved', () async {
    expect(await const TripHistoryStore().load('u1'), isEmpty);
  });

  test('saves name, date/time and campus flag; newest first', () async {
    const store = TripHistoryStore();
    await store.add('u1', _trip('a', DateTime(2026, 12, 1, 9, 5)));
    await store.add(
      'u1',
      CompletedTrip(
        id: 'b',
        destinationName: 'Faculty of Engineering',
        completedAt: DateTime(2026, 12, 2, 14, 32),
        campus: true,
      ),
    );

    final trips = await store.load('u1');
    expect(trips.map((t) => t.id), ['b', 'a']);
    expect(trips.first.destinationName, 'Faculty of Engineering');
    expect(trips.first.completedAt, DateTime(2026, 12, 2, 14, 32));
    expect(trips.first.campus, isTrue);
    expect(trips.last.campus, isFalse);
  });

  test('the same trip is never stored twice', () async {
    const store = TripHistoryStore();
    final trip = _trip('same', DateTime(2026, 12, 3, 10));
    await store.add('u1', trip);
    await store.add('u1', trip);
    await store.add('u1', _trip('same', DateTime(2026, 12, 3, 10, 1)));
    expect(await store.load('u1'), hasLength(1));
  });

  test('history survives an app restart (new store instance)', () async {
    await const TripHistoryStore().add('u1', _trip('a', DateTime(2026, 12, 3)));
    // A restarted app reads the same on-device preferences.
    final reopened = await const TripHistoryStore().load('u1');
    expect(reopened.single.id, 'a');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(TripHistoryStore.keyFor('u1')), isNotNull);
  });

  test('remove deletes one trip; clear deletes all (and persists)', () async {
    const store = TripHistoryStore();
    await store.add('u1', _trip('a', DateTime(2026, 12, 1)));
    await store.add('u1', _trip('b', DateTime(2026, 12, 2)));
    await store.add('u2', _trip('x', DateTime(2026, 12, 2)));

    expect((await store.remove('u1', 'a')).map((t) => t.id), ['b']);
    expect((await const TripHistoryStore().load('u1')).map((t) => t.id), ['b']);

    await store.clear('u1');
    expect(await const TripHistoryStore().load('u1'), isEmpty);
    // Other accounts are untouched.
    expect(await store.load('u2'), hasLength(1));
  });

  test('keeps the destination point; older records read it from the id',
      () async {
    const store = TripHistoryStore();
    await store.add(
      'u1',
      CompletedTrip(
        id: 'new',
        destinationName: 'Gate 3',
        completedAt: DateTime(2026, 12, 4),
        latitude: 32.2271,
        longitude: 35.2214,
      ),
    );
    final saved = (await store.load('u1')).single;
    expect(saved.destination?.latitude, 32.2271);
    expect(saved.destination?.longitude, 35.2214);

    final legacy = CompletedTrip.fromJson({
      'id': '1733480000000000@32.46,35.3',
      'name': 'Pharmacy',
      'completedAt': '2026-12-01T08:00:00Z',
    })!;
    expect(legacy.destination?.latitude, 32.46);
    expect(legacy.destination?.longitude, 35.3);

    final none = CompletedTrip.fromJson({
      'id': 'no-location',
      'completedAt': '2026-12-01T08:00:00Z',
    })!;
    expect(none.destination, isNull);
  });

  test('each account has its own history', () async {
    const store = TripHistoryStore();
    await store.add('u1', _trip('a', DateTime(2026, 12, 3)));
    expect(await store.load('u2'), isEmpty);
  });

  test('corrupt or malformed data does not crash and keeps valid trips',
      () async {
    SharedPreferences.setMockInitialValues({
      TripHistoryStore.keyFor('u1'):
          '[{"id":"ok","name":"Cafeteria","completedAt":"2026-12-01T08:00:00Z"},'
              '{"id":"","completedAt":"x"},42,'
              '{"id":"ok","name":"dup","completedAt":"2026-12-01T08:00:00Z"}]',
      TripHistoryStore.keyFor('u2'): 'not json',
    });
    const store = TripHistoryStore();
    final trips = await store.load('u1');
    expect(trips.single.destinationName, 'Cafeteria');
    expect(await store.load('u2'), isEmpty);
  });
}
