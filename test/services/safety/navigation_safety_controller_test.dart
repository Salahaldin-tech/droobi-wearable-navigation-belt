import 'package:droobi/core/enums/belt_connection_state.dart';
import 'package:droobi/services/navigation/navigation_service.dart';
import 'package:droobi/services/safety/device_readiness_service.dart';
import 'package:droobi/services/safety/navigation_safety_controller.dart';
import 'package:droobi/services/safety/safety_requirement.dart';
import 'package:flutter_test/flutter_test.dart';

import 'safety_fakes.dart';

void main() {
  late FakeDeviceReadiness readiness;
  late FakeSafetyBelt belt;
  late NavigationSafetyController controller;

  NavigationSafetyController create() => controller =
      NavigationSafetyController(readiness: readiness, belt: belt);

  /// Lets stream listeners run.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  setUp(() {
    readiness = FakeDeviceReadiness();
    belt = FakeSafetyBelt();
  });

  tearDown(() {
    if (controller.mounted) controller.dispose();
  });

  group('before navigation starts', () {
    test('is not ready until the first check finishes', () async {
      create();
      expect(controller.state.checked, isFalse);
      expect(controller.state.isReady, isFalse);
      await controller.refresh();
      expect(controller.state.isReady, isTrue);
      expect(controller.state.firstIssue, isNull);
    });

    test('reports problems in the order they must be fixed', () async {
      readiness
        ..locationOn = false
        ..bluetoothOn = false;
      belt = FakeSafetyBelt(BeltConnectionState.disconnected);
      await create().refresh();

      expect(controller.state.firstIssue, SafetyRequirement.locationService);
      expect(controller.state.statusOf(SafetyRequirement.bluetooth),
          RequirementStatus.actionNeeded);
      expect(controller.state.statusOf(SafetyRequirement.belt),
          RequirementStatus.actionNeeded);
      expect(controller.state.canSkipBelt, isFalse,
          reason: 'location must be fixed first');
    });

    test('asks for location permission, then is ready', () async {
      readiness.location = PermissionState.denied;
      await create().refresh();
      expect(controller.state.firstIssue, SafetyRequirement.locationPermission);

      await controller.resolve(SafetyRequirement.locationPermission);

      expect(readiness.calls, ['requestLocationPermission']);
      expect(controller.state.isReady, isTrue);
    });

    test('a permanently denied permission opens the app settings', () async {
      readiness.location = PermissionState.permanentlyDenied;
      await create().refresh();
      expect(controller.state.statusOf(SafetyRequirement.locationPermission),
          RequirementStatus.blocked);

      await controller.resolve(SafetyRequirement.locationPermission);

      expect(readiness.calls, ['openAppSettings']);
      expect(controller.state.isReady, isFalse);
    });

    test('location off opens the location settings; turning it on clears it',
        () async {
      readiness.locationOn = false;
      await create().refresh();

      await controller.resolve(SafetyRequirement.locationService);
      expect(readiness.calls, ['openLocationSettings']);

      readiness.switchLocation(true);
      await settle();
      expect(controller.state.isReady, isTrue);
    });

    test('Bluetooth permission and adapter are fixed in turn', () async {
      readiness
        ..bluetoothPermissionState = PermissionState.denied
        ..bluetoothOn = false;
      belt = FakeSafetyBelt(BeltConnectionState.disconnected);
      await create().refresh();

      await controller.resolve(controller.state.firstIssue!);
      expect(controller.state.firstIssue, SafetyRequirement.bluetooth);

      await controller.resolve(controller.state.firstIssue!);
      expect(controller.state.firstIssue, SafetyRequirement.belt);

      await controller.resolve(controller.state.firstIssue!);
      expect(belt.scanRequests, 1);
      expect(readiness.calls,
          ['requestBluetoothPermission', 'requestBluetoothOn']);
      expect(controller.state.isReady, isTrue);
    });

    test('a belt that is still searching is not ready', () async {
      belt = FakeSafetyBelt(BeltConnectionState.disconnected)
        ..scanResult = BeltConnectionState.scanning;
      await create().refresh();
      await controller.resolve(SafetyRequirement.belt);
      expect(controller.state.statusOf(SafetyRequirement.belt),
          RequirementStatus.inProgress);
      expect(controller.state.isReady, isFalse);

      belt.emit(BeltConnectionState.connected);
      await settle();
      expect(controller.state.isReady, isTrue);
    });

    test('the user can go without the belt once location is fine', () async {
      readiness.bluetoothOn = false;
      belt = FakeSafetyBelt(BeltConnectionState.disconnected);
      await create().refresh();
      expect(controller.state.canSkipBelt, isTrue);

      controller.skipBelt();

      expect(controller.state.isReady, isTrue);
      expect(controller.state.statusOf(SafetyRequirement.bluetooth),
          RequirementStatus.skipped);
      expect(controller.state.statusOf(SafetyRequirement.belt),
          RequirementStatus.skipped);
    });

    test('a belt connected over Bluetooth satisfies the Bluetooth checks',
        () async {
      // Android can report the adapter late; a live connection proves it.
      readiness.bluetoothOn = false;
      await create().refresh();
      expect(controller.state.isReady, isTrue);
    });

    test('failing platform checks count as not ready, without throwing',
        () async {
      readiness.failChecks = true;
      await create().refresh();
      expect(controller.state.checked, isTrue);
      expect(controller.state.firstIssue, SafetyRequirement.locationPermission);
    });

    test('nothing is paused while navigation is not running', () async {
      await create().refresh();
      readiness.switchLocation(false);
      await settle();
      expect(controller.state.isPaused, isFalse);
    });
  });

  group('during navigation', () {
    Future<void> navigating() async {
      await create().refresh();
      controller.startMonitoring();
    }

    test('turning location off pauses navigation', () async {
      await navigating();
      readiness.switchLocation(false);
      await settle();
      expect(controller.state.pausedBy, SafetyRequirement.locationService);
      expect(controller.state.monitoring, isFalse);
    });

    test('turning Bluetooth off pauses navigation', () async {
      await navigating();
      readiness.switchBluetooth(false);
      belt.emit(BeltConnectionState.reconnecting);
      await settle();
      expect(controller.state.pausedBy, SafetyRequirement.bluetooth);
    });

    test('losing the belt pauses navigation', () async {
      await navigating();
      belt.emit(BeltConnectionState.reconnecting);
      await settle();
      expect(controller.state.pausedBy, SafetyRequirement.belt);
    });

    test('the first hazard is kept until navigation resumes', () async {
      await navigating();
      belt.emit(BeltConnectionState.reconnecting);
      await settle();
      readiness.switchLocation(false);
      await settle();
      expect(controller.state.pausedBy, SafetyRequirement.belt);
      expect(controller.state.firstIssue, SafetyRequirement.locationService);
    });

    test('a revoked permission found on refresh pauses navigation', () async {
      await navigating();
      readiness.location = PermissionState.denied;
      await controller.refresh();
      expect(controller.state.pausedBy, SafetyRequirement.locationPermission);
    });

    test('resuming clears the pause and watches again', () async {
      await navigating();
      belt.emit(BeltConnectionState.reconnecting);
      await settle();
      belt.emit(BeltConnectionState.connected);
      await settle();
      expect(controller.state.isReady, isTrue);
      expect(controller.state.isPaused, isTrue,
          reason: 'resuming is the user\'s decision');

      controller.startMonitoring();
      expect(controller.state.isPaused, isFalse);
      expect(controller.state.monitoring, isTrue);
    });

    test('without the belt, Bluetooth and belt changes are ignored', () async {
      belt = FakeSafetyBelt(BeltConnectionState.disconnected);
      await create().refresh();
      controller
        ..skipBelt()
        ..startMonitoring();

      readiness.switchBluetooth(false);
      belt.emit(BeltConnectionState.scanFailed);
      await settle();
      expect(controller.state.isPaused, isFalse);
    });

    test('a belt that connects later is watched again', () async {
      belt = FakeSafetyBelt(BeltConnectionState.disconnected);
      await create().refresh();
      controller
        ..skipBelt()
        ..startMonitoring();

      belt.emit(BeltConnectionState.connected);
      await settle();
      expect(controller.state.beltSkipped, isFalse);

      belt.emit(BeltConnectionState.reconnecting);
      await settle();
      expect(controller.state.pausedBy, SafetyRequirement.belt);
    });

    test('lost GPS signal warns without pausing, and clears', () async {
      await navigating();
      controller.reportNavigationState(NavigationState.gpsUnavailable);
      expect(controller.state.gpsSignalLost, isTrue);
      expect(controller.state.isPaused, isFalse);

      controller.reportNavigationState(NavigationState.navigating);
      expect(controller.state.gpsSignalLost, isFalse);
    });

    test('arrival stops watching, so later changes do not alarm', () async {
      await navigating();
      controller.reportNavigationState(NavigationState.arrived);
      belt.emit(BeltConnectionState.disconnected);
      await settle();
      expect(controller.state.monitoring, isFalse);
      expect(controller.state.isPaused, isFalse);
    });
  });

  test('stops listening when disposed', () async {
    await create().refresh();
    controller.dispose();
    readiness.switchLocation(false);
    belt.emit(BeltConnectionState.disconnected);
    await settle();
  });
}
