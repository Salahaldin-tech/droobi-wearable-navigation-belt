import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../accessibility/feedback_service.dart';

/// Gets the user's attention for a safety message without relying on the
/// screen: the phone vibrates and the message is spoken.
abstract class SafetyAlerter {
  /// [urgent] messages (navigation paused) vibrate several times and
  /// interrupt other speech; others vibrate once.
  Future<void> alert(String message, {bool urgent = true});
}

/// [SafetyAlerter] using the app's speech feedback and the phone's haptics.
///
/// Uses Flutter's built-in haptics, so no extra plugin is needed. Failures
/// are logged and never interrupt the caller.
class PhoneSafetyAlerter implements SafetyAlerter {
  PhoneSafetyAlerter({
    required FeedbackService feedback,
    Future<void> Function()? vibrate,
    this.urgentPulses = 3,
    this.pulseGap = const Duration(milliseconds: 350),
  })  : _feedback = feedback,
        _vibrate = vibrate ?? HapticFeedback.vibrate;

  final FeedbackService _feedback;
  final Future<void> Function() _vibrate;

  final int urgentPulses;
  final Duration pulseGap;

  @override
  Future<void> alert(String message, {bool urgent = true}) async {
    await Future.wait([
      _pulse(urgent ? urgentPulses : 1),
      _speak(message, urgent),
    ]);
  }

  Future<void> _pulse(int count) async {
    for (var i = 0; i < count; i++) {
      if (i > 0) await Future<void>.delayed(pulseGap);
      try {
        await _vibrate();
      } catch (error) {
        debugPrint('Safety alert: vibration failed: $error');
        return;
      }
    }
  }

  Future<void> _speak(String message, bool urgent) async {
    try {
      await _feedback.announce(
        message,
        priority:
            urgent ? AnnouncementPriority.high : AnnouncementPriority.normal,
      );
    } catch (error) {
      debugPrint('Safety alert: announcement failed: $error');
    }
  }
}
