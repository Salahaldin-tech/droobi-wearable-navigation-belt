import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

/// Result of a permission check or request.
enum PermissionState { granted, denied, permanentlyDenied }

/// Reads and requests the phone capabilities navigation depends on:
/// location permission and service, Bluetooth permission and adapter.
///
/// Only this interface is used by the safety logic, so it can be tested
/// without a device. It never talks to the belt itself; belt connection
/// stays with BeltConnectionService.
abstract class DeviceReadinessService {
  Future<PermissionState> locationPermission();

  /// Shows the system location permission prompt when Android allows it.
  Future<PermissionState> requestLocationPermission();

  Future<bool> isLocationServiceOn();

  /// Emits whenever location services are switched on or off.
  Stream<bool> get locationServiceChanges;

  Future<PermissionState> bluetoothPermission();

  /// Shows the system "Nearby devices" (Bluetooth) permission prompt.
  Future<PermissionState> requestBluetoothPermission();

  Future<bool> isBluetoothOn();

  /// Emits whenever the Bluetooth adapter is switched on or off.
  Stream<bool> get bluetoothChanges;

  /// Asks the system to switch Bluetooth on (Android shows a prompt).
  Future<void> requestBluetoothOn();

  /// Opens this app's page in the system settings, for permissions the user
  /// has permanently denied.
  Future<void> openAppSettings();

  Future<void> openLocationSettings();
}

/// [DeviceReadinessService] backed by geolocator, permission_handler and
/// flutter_blue_plus, which the app already uses.
class PlatformDeviceReadinessService implements DeviceReadinessService {
  PlatformDeviceReadinessService({
    this.adapterStateTimeout = const Duration(seconds: 3),
  });

  /// The Bluetooth adapter reports "unknown" briefly after start-up; wait
  /// this long for a real state before treating Bluetooth as off.
  final Duration adapterStateTimeout;

  static const _bluetoothPermissions = <ph.Permission>[
    ph.Permission.bluetoothScan,
    ph.Permission.bluetoothConnect,
  ];

  /// Runtime Bluetooth permissions only exist on Android (12+);
  /// permission_handler reports them as granted on older versions.
  bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<PermissionState> locationPermission() async =>
      _fromGeolocator(await Geolocator.checkPermission());

  @override
  Future<PermissionState> requestLocationPermission() async =>
      _fromGeolocator(await Geolocator.requestPermission());

  @override
  Future<bool> isLocationServiceOn() => Geolocator.isLocationServiceEnabled();

  @override
  Stream<bool> get locationServiceChanges => Geolocator.getServiceStatusStream()
      .map((status) => status == ServiceStatus.enabled)
      .distinct();

  @override
  Future<PermissionState> bluetoothPermission() async {
    if (!_isAndroid) return PermissionState.granted;
    final statuses = await Future.wait(
      _bluetoothPermissions.map((permission) => permission.status),
    );
    return _combine(statuses);
  }

  @override
  Future<PermissionState> requestBluetoothPermission() async {
    if (!_isAndroid) return PermissionState.granted;
    final results = await _bluetoothPermissions.request();
    return _combine(results.values);
  }

  @override
  Future<bool> isBluetoothOn() async {
    try {
      final state = await FlutterBluePlus.adapterState
          .where((state) => state != BluetoothAdapterState.unknown)
          .first
          .timeout(adapterStateTimeout);
      return state == BluetoothAdapterState.on;
    } on TimeoutException {
      return false;
    }
  }

  @override
  Stream<bool> get bluetoothChanges => FlutterBluePlus.adapterState
      .where((state) => state != BluetoothAdapterState.unknown)
      .map((state) => state == BluetoothAdapterState.on)
      .distinct();

  @override
  Future<void> requestBluetoothOn() async {
    // Apps cannot switch Bluetooth on outside Android; the user is told to
    // use the system controls instead.
    if (_isAndroid) await FlutterBluePlus.turnOn();
  }

  @override
  Future<void> openAppSettings() => Geolocator.openAppSettings();

  @override
  Future<void> openLocationSettings() => Geolocator.openLocationSettings();

  static PermissionState _fromGeolocator(LocationPermission permission) =>
      switch (permission) {
        LocationPermission.always ||
        LocationPermission.whileInUse =>
          PermissionState.granted,
        LocationPermission.deniedForever => PermissionState.permanentlyDenied,
        LocationPermission.denied ||
        LocationPermission.unableToDetermine =>
          PermissionState.denied,
      };

  static PermissionState _combine(Iterable<ph.PermissionStatus> statuses) {
    if (statuses.every((status) => status.isGranted || status.isLimited)) {
      return PermissionState.granted;
    }
    if (statuses.any((status) => status.isPermanentlyDenied)) {
      return PermissionState.permanentlyDenied;
    }
    return PermissionState.denied;
  }
}
