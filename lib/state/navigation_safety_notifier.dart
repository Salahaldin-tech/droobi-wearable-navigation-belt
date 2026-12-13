import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/safety/device_readiness_service.dart';
import '../services/safety/navigation_safety_controller.dart';
import '../services/safety/safety_alerter.dart';
import 'belt_connection_notifier.dart';
import 'voice_command_notifier.dart' show feedbackServiceProvider;

final deviceReadinessServiceProvider = Provider<DeviceReadinessService>(
  (ref) => PlatformDeviceReadinessService(),
);

final safetyAlerterProvider = Provider<SafetyAlerter>(
  (ref) => PhoneSafetyAlerter(feedback: ref.read(feedbackServiceProvider)),
);

/// One safety session per navigation screen; released when it closes.
final navigationSafetyProvider = StateNotifierProvider.autoDispose<
    NavigationSafetyController, NavigationSafetyState>(
  (ref) => NavigationSafetyController(
    readiness: ref.read(deviceReadinessServiceProvider),
    belt: ref.read(beltConnectionServiceProvider),
  ),
);
