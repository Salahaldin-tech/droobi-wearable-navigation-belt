import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/completed_trip.dart';
import '../services/history/trip_history_store.dart';
import 'auth_state_notifier.dart';

final tripHistoryStoreProvider = Provider<TripHistoryStore>((ref) {
  return const TripHistoryStore();
});

/// Storage key for an account; trips taken while signed out are kept under
/// "guest".
String tripHistoryAccountId(String? uid) => uid ?? 'guest';

/// Completed trips for the current account, newest first. Stays loading
/// until the signed-in account is known, so one account never briefly shows
/// another's (or the guest) history.
final tripHistoryProvider =
    StateNotifierProvider<TripHistoryNotifier, AsyncValue<List<CompletedTrip>>>(
        (ref) {
  final store = ref.watch(tripHistoryStoreProvider);
  final account = ref.watch(authStateProvider).whenOrNull(
        data: (user) => tripHistoryAccountId(user?.uid),
      );
  return TripHistoryNotifier(store, account);
});

/// Saves completed trips. Waits for the signed-in account so a trip is never
/// filed under the wrong account while sign-in state is still loading.
final tripRecorderProvider = Provider<TripRecorder>((ref) {
  return TripRecorder(ref);
});

class TripRecorder {
  TripRecorder(this._ref);

  final Ref _ref;

  /// Stores a trip whose arrival was confirmed (duplicate ids are ignored)
  /// and refreshes the visible history.
  Future<void> record(CompletedTrip trip) async {
    final user = await _ref.read(authStateProvider.future);
    await _ref
        .read(tripHistoryStoreProvider)
        .add(tripHistoryAccountId(user?.uid), trip);
    _ref.invalidate(tripHistoryProvider);
  }
}

class TripHistoryNotifier
    extends StateNotifier<AsyncValue<List<CompletedTrip>>> {
  TripHistoryNotifier(this._store, this._accountId)
      : super(const AsyncValue.loading()) {
    final accountId = _accountId;
    if (accountId != null) _load(accountId);
  }

  final TripHistoryStore _store;
  final String? _accountId;

  /// Deletes one trip from this account's history.
  Future<void> deleteTrip(String tripId) async {
    final accountId = _accountId;
    if (accountId == null) return;
    final trips = await _store.remove(accountId, tripId);
    if (mounted) state = AsyncValue.data(trips);
  }

  /// Deletes this account's whole history.
  Future<void> deleteAll() async {
    final accountId = _accountId;
    if (accountId == null) return;
    await _store.clear(accountId);
    if (mounted) state = const AsyncValue.data([]);
  }

  Future<void> _load(String accountId) async {
    try {
      final trips = await _store.load(accountId);
      if (mounted) state = AsyncValue.data(trips);
    } catch (error, stack) {
      if (mounted) state = AsyncValue.error(error, stack);
    }
  }
}
