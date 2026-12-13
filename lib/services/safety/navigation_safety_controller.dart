import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/enums/belt_connection_state.dart';
import '../ble/belt_connection_service.dart';
import '../navigation/navigation_service.dart';
import 'device_readiness_service.dart';
import 'safety_requirement.dart';

/// Everything the navigation screen needs to know about safety.
@immutable
class NavigationSafetyState {
  const NavigationSafetyState({
    this.statuses = const {},
    this.checked = false,
    this.beltSkipped = false,
    this.monitoring = false,
    this.pausedBy,
    this.gpsSignalLost = false,
  });

  /// Last known status of each requirement.
  final Map<SafetyRequirement, RequirementStatus> statuses;

  /// True once every requirement has been checked at least once.
  final bool checked;

  /// The user chose to navigate without the belt for this trip.
  final bool beltSkipped;

  /// Navigation is running and requirement changes are watched as hazards.
  final bool monitoring;

  /// The requirement whose loss paused navigation, until it is resumed.
  final SafetyRequirement? pausedBy;

  /// The navigation engine reports no usable GPS fixes. Guidance recovers
  /// by itself, so this warns but does not pause.
  final bool gpsSignalLost;

  RequirementStatus statusOf(SafetyRequirement requirement) {
    if (beltSkipped && requirement.isBeltRelated) {
      return RequirementStatus.skipped;
    }
    return statuses[requirement] ?? RequirementStatus.unknown;
  }

  /// The next requirement to fix, in dependency order; null when none.
  SafetyRequirement? get firstIssue {
    for (final requirement in SafetyRequirement.values) {
      if (!statusOf(requirement).isSatisfied) return requirement;
    }
    return null;
  }

  bool get isReady => checked && firstIssue == null;

  bool get isPaused => pausedBy != null;

  /// Location is fine and only belt-related steps remain, so the user may
  /// choose on-screen guidance without the belt.
  bool get canSkipBelt =>
      checked && !beltSkipped && (firstIssue?.isBeltRelated ?? false);

  NavigationSafetyState copyWith({
    Map<SafetyRequirement, RequirementStatus>? statuses,
    bool? checked,
    bool? beltSkipped,
    bool? monitoring,
    SafetyRequirement? Function()? pausedBy,
    bool? gpsSignalLost,
  }) =>
      NavigationSafetyState(
        statuses: statuses ?? this.statuses,
        checked: checked ?? this.checked,
        beltSkipped: beltSkipped ?? this.beltSkipped,
        monitoring: monitoring ?? this.monitoring,
        pausedBy: pausedBy != null ? pausedBy() : this.pausedBy,
        gpsSignalLost: gpsSignalLost ?? this.gpsSignalLost,
      );
}

/// Checks that navigation can guide the user safely, helps fix what is
/// missing, and pauses navigation when something is lost on the way.
///
/// Holds no UI: the screen shows [state], calls [resolve] for the user's
/// chosen fix, and reacts when [NavigationSafetyState.pausedBy] is set.
class NavigationSafetyController extends StateNotifier<NavigationSafetyState> {
  NavigationSafetyController({
    required DeviceReadinessService readiness,
    required BeltConnectionService belt,
  })  : _readiness = readiness,
        _belt = belt,
        super(const NavigationSafetyState()) {
    _subscriptions.addAll([
      readiness.locationServiceChanges.listen(
        (on) => _set(SafetyRequirement.locationService, _onOff(on)),
        onError: _logStreamError,
      ),
      readiness.bluetoothChanges.listen(
        (on) => _set(SafetyRequirement.bluetooth, _onOff(on)),
        onError: _logStreamError,
      ),
      belt.connectionState.listen(_onBeltState, onError: _logStreamError),
    ]);
  }

  final DeviceReadinessService _readiness;
  final BeltConnectionService _belt;
  final List<StreamSubscription<Object?>> _subscriptions = [];

  /// Discards results of an older [refresh] that finishes after a newer one.
  int _refreshGeneration = 0;

  /// Checks every requirement again, e.g. at start or when the user comes
  /// back from the system settings.
  Future<void> refresh() async {
    final generation = ++_refreshGeneration;
    final (locationPermission, locationOn, bluetoothPermission, bluetoothOn) =
        await (
      _safely(_readiness.locationPermission, PermissionState.denied),
      _safely(_readiness.isLocationServiceOn, false),
      _safely(_readiness.bluetoothPermission, PermissionState.denied),
      _safely(_readiness.isBluetoothOn, false),
    ).wait;
    if (!mounted || generation != _refreshGeneration) return;

    var statuses = <SafetyRequirement, RequirementStatus>{
      SafetyRequirement.locationPermission: _fromPermission(locationPermission),
      SafetyRequirement.locationService: _onOff(locationOn),
      SafetyRequirement.bluetoothPermission:
          _fromPermission(bluetoothPermission),
      SafetyRequirement.bluetooth: _onOff(bluetoothOn),
      SafetyRequirement.belt: _fromBelt(_belt.currentState),
    };
    if (statuses[SafetyRequirement.belt] == RequirementStatus.ok) {
      statuses = _beltConnected(statuses);
    }
    _emit(state.copyWith(statuses: statuses, checked: true));
  }

  /// Performs the fix for [requirement]: asks for a permission, opens the
  /// matching settings, switches Bluetooth on or connects the belt.
  Future<void> resolve(SafetyRequirement requirement) async {
    final blocked = state.statusOf(requirement) == RequirementStatus.blocked;
    try {
      switch (requirement) {
        case SafetyRequirement.locationPermission:
          blocked
              ? await _readiness.openAppSettings()
              : await _readiness.requestLocationPermission();
        case SafetyRequirement.locationService:
          await _readiness.openLocationSettings();
        case SafetyRequirement.bluetoothPermission:
          blocked
              ? await _readiness.openAppSettings()
              : await _readiness.requestBluetoothPermission();
        case SafetyRequirement.bluetooth:
          _set(requirement, RequirementStatus.inProgress);
          await _readiness.requestBluetoothOn();
        case SafetyRequirement.belt:
          // Progress arrives through the belt's connection state stream.
          await _belt.scanAndConnect();
      }
    } catch (error) {
      debugPrint('Navigation safety: could not resolve $requirement: $error');
    }
    if (mounted) await refresh();
  }

  /// Guidance continues on screen only; Bluetooth and the belt are no
  /// longer required or watched. Undone if the belt connects later.
  void skipBelt() => _emit(state.copyWith(beltSkipped: true));

  /// Navigation (re)started: watch for hazards from now on.
  void startMonitoring() => _emit(state.copyWith(
        monitoring: true,
        pausedBy: () => null,
        gpsSignalLost: false,
      ));

  /// Follows the navigation engine's state, for GPS warnings and to stop
  /// watching once the trip has ended.
  void reportNavigationState(NavigationState navigationState) {
    if (!state.monitoring) return;
    switch (navigationState) {
      case NavigationState.gpsUnavailable:
        _emit(state.copyWith(gpsSignalLost: true));
      case NavigationState.navigating:
        _emit(state.copyWith(gpsSignalLost: false));
      case NavigationState.arrived:
      case NavigationState.routeUnavailable:
        _emit(state.copyWith(monitoring: false, gpsSignalLost: false));
      case NavigationState.idle:
      case NavigationState.starting:
      case NavigationState.recovering:
      case NavigationState.stopped:
        break;
    }
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }

  // ---------------------------------------------------------------------------

  void _onBeltState(BeltConnectionState beltState) {
    if (!mounted) return;
    final status = _fromBelt(beltState);
    if (status != RequirementStatus.ok) {
      _set(SafetyRequirement.belt, status);
      return;
    }
    // A connected belt proves Bluetooth works, and means it is in use again
    // even if the user had chosen to go without it.
    _emit(state.copyWith(
      statuses: _beltConnected(state.statuses),
      beltSkipped: false,
    ));
  }

  void _set(SafetyRequirement requirement, RequirementStatus status) {
    if (!mounted || state.statuses[requirement] == status) return;
    _emit(state.copyWith(statuses: {...state.statuses, requirement: status}));
  }

  /// Publishes [next], pausing navigation if a requirement was lost while
  /// monitoring.
  void _emit(NavigationSafetyState next) {
    if (!mounted) return;
    if (next.monitoring && !next.isPaused && next.checked) {
      final hazard = next.firstIssue;
      if (hazard != null) {
        next = next.copyWith(monitoring: false, pausedBy: () => hazard);
      }
    }
    state = next;
  }

  static Map<SafetyRequirement, RequirementStatus> _beltConnected(
    Map<SafetyRequirement, RequirementStatus> statuses,
  ) =>
      {
        ...statuses,
        SafetyRequirement.bluetoothPermission: RequirementStatus.ok,
        SafetyRequirement.bluetooth: RequirementStatus.ok,
        SafetyRequirement.belt: RequirementStatus.ok,
      };

  static RequirementStatus _onOff(bool on) =>
      on ? RequirementStatus.ok : RequirementStatus.actionNeeded;

  static RequirementStatus _fromPermission(PermissionState permission) =>
      switch (permission) {
        PermissionState.granted => RequirementStatus.ok,
        PermissionState.denied => RequirementStatus.actionNeeded,
        PermissionState.permanentlyDenied => RequirementStatus.blocked,
      };

  static RequirementStatus _fromBelt(BeltConnectionState beltState) =>
      switch (beltState) {
        BeltConnectionState.connected => RequirementStatus.ok,
        BeltConnectionState.scanning ||
        BeltConnectionState.connecting ||
        BeltConnectionState.reconnecting =>
          RequirementStatus.inProgress,
        BeltConnectionState.disconnected ||
        BeltConnectionState.scanFailed =>
          RequirementStatus.actionNeeded,
      };

  /// A failing platform check counts as "not ready" instead of crashing.
  static Future<T> _safely<T>(Future<T> Function() check, T fallback) async {
    try {
      return await check();
    } catch (error) {
      debugPrint('Navigation safety: check failed: $error');
      return fallback;
    }
  }

  static void _logStreamError(Object error) =>
      debugPrint('Navigation safety: status stream error: $error');
}
