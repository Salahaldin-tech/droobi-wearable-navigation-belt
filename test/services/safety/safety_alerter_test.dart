import 'package:droobi/services/accessibility/feedback_service.dart';
import 'package:droobi/services/safety/safety_alerter.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingFeedback implements FeedbackService {
  final spoken = <(String, AnnouncementPriority)>[];
  bool fail = false;

  @override
  Future<void> announce(
    String message, {
    AnnouncementPriority priority = AnnouncementPriority.normal,
  }) async {
    if (fail) throw StateError('tts unavailable');
    spoken.add((message, priority));
  }

  @override
  Future<void> stop() async {}
}

void main() {
  late _RecordingFeedback feedback;
  late int pulses;

  PhoneSafetyAlerter alerter({bool vibrationFails = false}) =>
      PhoneSafetyAlerter(
        feedback: feedback,
        pulseGap: Duration.zero,
        vibrate: () async {
          if (vibrationFails) throw StateError('no vibrator');
          pulses++;
        },
      );

  setUp(() {
    feedback = _RecordingFeedback();
    pulses = 0;
  });

  test('an urgent alert vibrates three times and speaks with high priority',
      () async {
    await alerter().alert('Location was turned off.');
    expect(pulses, 3);
    expect(feedback.spoken,
        [('Location was turned off.', AnnouncementPriority.high)]);
  });

  test('a non-urgent alert vibrates once at normal priority', () async {
    await alerter().alert('GPS signal lost.', urgent: false);
    expect(pulses, 1);
    expect(feedback.spoken.single.$2, AnnouncementPriority.normal);
  });

  test('vibration failure still speaks the message', () async {
    await alerter(vibrationFails: true).alert('Bluetooth was turned off.');
    expect(feedback.spoken, hasLength(1));
  });

  test('speech failure never throws', () async {
    feedback.fail = true;
    await expectLater(alerter().alert('The belt disconnected.'), completes);
    expect(pulses, 3);
  });
}
