import 'dart:async';

import 'package:droobi/core/enums/belt_connection_state.dart';
import 'package:droobi/services/accessibility/feedback_service.dart';
import 'package:droobi/services/ble/belt_connection_service.dart';
import 'package:droobi/services/safety/device_readiness_service.dart';
import 'package:droobi/services/safety/safety_alerter.dart';

/// Phone capabilities under test control. Everything is ready by default.
class FakeDeviceReadiness implements DeviceReadinessService {
  FakeDeviceReadiness({
    this.location = PermissionState.granted,
    this.locationOn = true,
    this.bluetoothPermissionState = PermissionState.granted,
    this.bluetoothOn = true,
  });

  PermissionState location;
  bool locationOn;
  PermissionState bluetoothPermissionState;
  bool bluetoothOn;

  /// What a permission request returns; defaults to granting it.
  PermissionState locationRequestResult = PermissionState.granted;
  PermissionState bluetoothRequestResult = PermissionState.granted;

  /// Makes every check throw, to test platform failures.
  bool failChecks = false;

  final calls = <String>[];

  final _locationChanges = StreamController<bool>.broadcast();
  final _bluetoothChanges = StreamController<bool>.broadcast();

  /// Simulates the user switching location services from the system.
  void switchLocation(bool on) {
    locationOn = on;
    _locationChanges.add(on);
  }

  /// Simulates the user switching the Bluetooth adapter.
  void switchBluetooth(bool on) {
    bluetoothOn = on;
    _bluetoothChanges.add(on);
  }

  T _check<T>(T value) {
    if (failChecks) throw StateError('platform check failed');
    return value;
  }

  @override
  Future<PermissionState> locationPermission() async => _check(location);

  @override
  Future<PermissionState> requestLocationPermission() async {
    calls.add('requestLocationPermission');
    return location = locationRequestResult;
  }

  @override
  Future<bool> isLocationServiceOn() async => _check(locationOn);

  @override
  Stream<bool> get locationServiceChanges => _locationChanges.stream;

  @override
  Future<PermissionState> bluetoothPermission() async =>
      _check(bluetoothPermissionState);

  @override
  Future<PermissionState> requestBluetoothPermission() async {
    calls.add('requestBluetoothPermission');
    return bluetoothPermissionState = bluetoothRequestResult;
  }

  @override
  Future<bool> isBluetoothOn() async => _check(bluetoothOn);

  @override
  Stream<bool> get bluetoothChanges => _bluetoothChanges.stream;

  @override
  Future<void> requestBluetoothOn() async {
    calls.add('requestBluetoothOn');
    switchBluetooth(true);
  }

  @override
  Future<void> openAppSettings() async => calls.add('openAppSettings');

  @override
  Future<void> openLocationSettings() async =>
      calls.add('openLocationSettings');
}

/// A belt whose connection state the test drives.
class FakeSafetyBelt implements BeltConnectionService {
  FakeSafetyBelt([this._state = BeltConnectionState.connected]);

  BeltConnectionState _state;
  int scanRequests = 0;

  /// State the belt reaches when [scanAndConnect] is called.
  BeltConnectionState scanResult = BeltConnectionState.connected;

  final _states = StreamController<BeltConnectionState>.broadcast();

  void emit(BeltConnectionState state) {
    _state = state;
    _states.add(state);
  }

  @override
  BeltConnectionState get currentState => _state;

  @override
  Stream<BeltConnectionState> get connectionState => _states.stream;

  @override
  Future<void> scanAndConnect() async {
    scanRequests++;
    emit(scanResult);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class RecordingSafetyAlerter implements SafetyAlerter {
  final alerts = <(String, bool)>[];

  @override
  Future<void> alert(String message, {bool urgent = true}) async {
    alerts.add((message, urgent));
  }
}

/// Records spoken announcements. With [holdSpeech] each announcement stays
/// "speaking" until [finishSpeech], like a slow speech engine.
class RecordingFeedbackService implements FeedbackService {
  final spoken = <(String, AnnouncementPriority)>[];
  bool holdSpeech = false;
  final _pending = <Completer<void>>[];

  List<String> get messages => [for (final (message, _) in spoken) message];

  @override
  Future<void> announce(
    String message, {
    AnnouncementPriority priority = AnnouncementPriority.normal,
  }) {
    spoken.add((message, priority));
    if (!holdSpeech) return Future.value();
    final done = Completer<void>();
    _pending.add(done);
    return done.future;
  }

  void finishSpeech() {
    for (final done in _pending) {
      done.complete();
    }
    _pending.clear();
  }

  @override
  Future<void> stop() async {}
}
