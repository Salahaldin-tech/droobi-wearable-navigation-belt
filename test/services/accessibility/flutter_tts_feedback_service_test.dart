import 'package:droobi/services/accessibility/feedback_service.dart';
import 'package:droobi/services/accessibility/flutter_tts_feedback_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// A speech engine that records calls; the test plays the platform's
/// completion, error and cancel callbacks.
class _FakeTts extends FlutterTts {
  final calls = <String>[];

  @override
  Future<dynamic> speak(String text, {bool focus = false}) async {
    calls.add('speak $text');
    return 1;
  }

  @override
  Future<dynamic> stop() async {
    calls.add('stop');
    return 1;
  }

  @override
  Future<dynamic> setSpeechRate(double rate) async => 1;

  @override
  Future<dynamic> setVolume(double volume) async => 1;

  @override
  Future<dynamic> setPitch(double pitch) async => 1;

  List<String> get spoken => [
        for (final call in calls)
          if (call.startsWith('speak ')) call.substring(6)
      ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeTts tts;
  late FlutterTtsFeedbackService feedback;

  setUp(() {
    tts = _FakeTts();
    feedback = FlutterTtsFeedbackService(tts: tts);
  });

  test('a lower priority never talks over a higher one being spoken', () async {
    await feedback.announce('Navigation paused',
        priority: AnnouncementPriority.high);
    await feedback.announce('left. left.', priority: AnnouncementPriority.low);
    expect(tts.spoken, ['Navigation paused']);
  });

  test('once speech has finished, lower priorities are spoken again', () async {
    await feedback.announce('Navigation paused',
        priority: AnnouncementPriority.high);
    tts.completionHandler!();
    await feedback.announce('left. left.', priority: AnnouncementPriority.low);
    expect(tts.spoken, ['Navigation paused', 'left. left.']);
  });

  test('a speech error also frees the voice', () async {
    await feedback.announce('Navigation paused',
        priority: AnnouncementPriority.high);
    tts.errorHandler!('engine error');
    await feedback.announce('left. left.', priority: AnnouncementPriority.low);
    expect(tts.spoken, ['Navigation paused', 'left. left.']);
  });

  test('higher or equal priority interrupts what is speaking', () async {
    await feedback.announce('forward. forward.',
        priority: AnnouncementPriority.low);
    await feedback.announce('left. left.', priority: AnnouncementPriority.low);
    await feedback.announce('Navigation paused',
        priority: AnnouncementPriority.high);
    expect(tts.calls, [
      'speak forward. forward.',
      'stop',
      'speak left. left.',
      'stop',
      'speak Navigation paused',
    ]);
  });

  test('the cancel of an interrupted message keeps the new priority', () async {
    await feedback.announce('forward. forward.',
        priority: AnnouncementPriority.low);
    await feedback.announce('Navigation paused',
        priority: AnnouncementPriority.high);
    // The interrupted direction reports "cancelled" after the alert began.
    tts.cancelHandler?.call();
    await feedback.announce('left. left.', priority: AnnouncementPriority.low);
    expect(tts.spoken, ['forward. forward.', 'Navigation paused']);
  });
}
