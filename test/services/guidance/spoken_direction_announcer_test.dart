import 'package:droobi/models/navigation_direction.dart';
import 'package:droobi/services/accessibility/feedback_service.dart';
import 'package:droobi/services/guidance/spoken_direction_announcer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../safety/safety_fakes.dart';

String _words(NavigationDirection direction) => switch (direction) {
      NavigationDirection.forward => 'forward',
      NavigationDirection.left => 'left',
      NavigationDirection.right => 'right',
      _ => direction.name,
    };

void main() {
  late RecordingFeedbackService feedback;
  late SpokenDirectionAnnouncer announcer;
  late int feedbackLookups;

  setUp(() {
    feedback = RecordingFeedbackService();
    feedbackLookups = 0;
    announcer = SpokenDirectionAnnouncer(feedback: () {
      feedbackLookups++;
      return feedback;
    });
  });

  bool show(NavigationDirection? direction, {bool enabled = true}) =>
      announcer.update(
        enabled: enabled,
        direction: direction,
        describe: _words,
      );

  test('the initial direction is said twice, at low priority', () {
    expect(show(NavigationDirection.forward), isTrue);
    expect(feedback.spoken, [('forward. forward.', AnnouncementPriority.low)]);
  });

  test('a new direction is said twice', () {
    show(NavigationDirection.forward);
    show(NavigationDirection.left);
    expect(feedback.messages, ['forward. forward.', 'left. left.']);
  });

  test('repeated updates with the same direction stay silent', () {
    for (var i = 0; i < 20; i++) {
      show(NavigationDirection.forward);
    }
    expect(feedback.messages, ['forward. forward.']);
  });

  test('no direction in between does not repeat the same direction', () {
    show(NavigationDirection.left);
    show(null); // calculating / GPS lost / recovering
    show(null);
    show(NavigationDirection.left);
    expect(feedback.messages, ['left. left.']);

    show(NavigationDirection.right);
    expect(feedback.messages, ['left. left.', 'right. right.']);
  });

  test('changing back to an earlier direction is a real change', () {
    show(NavigationDirection.forward);
    show(NavigationDirection.left);
    show(NavigationDirection.forward);
    expect(feedback.messages,
        ['forward. forward.', 'left. left.', 'forward. forward.']);
  });

  test(
      'disabled (belt in use): silent, nothing remembered, no speech '
      'service touched', () {
    show(NavigationDirection.forward, enabled: false);
    show(NavigationDirection.left, enabled: false);
    expect(feedback.spoken, isEmpty);
    expect(feedbackLookups, 0);
    expect(announcer.lastSpoken, isNull);

    // Belt-free from here: the current direction is the initial one.
    show(NavigationDirection.left);
    expect(feedback.messages, ['left. left.']);
  });

  test('reset makes the next direction an initial direction again', () {
    show(NavigationDirection.forward);
    announcer.reset();
    show(NavigationDirection.forward);
    expect(feedback.messages, ['forward. forward.', 'forward. forward.']);
  });

  test('never waits for speech: updates return at once while speaking', () {
    feedback.holdSpeech = true; // nothing ever finishes speaking
    final stopwatch = Stopwatch()..start();
    show(NavigationDirection.forward);
    show(NavigationDirection.left);
    show(NavigationDirection.left);
    show(NavigationDirection.right);
    stopwatch.stop();

    expect(feedback.messages,
        ['forward. forward.', 'left. left.', 'right. right.']);
    expect(stopwatch.elapsedMilliseconds, lessThan(50));
    feedback.finishSpeech();
  });

  test('a failing speech engine never reaches the caller', () async {
    final failing = SpokenDirectionAnnouncer(
      feedback: () => throw StateError('no speech engine'),
    );
    expect(
      failing.update(
        enabled: true,
        direction: NavigationDirection.left,
        describe: _words,
      ),
      isTrue,
    );
    await Future<void>.delayed(Duration.zero); // let the failure surface
  });
}
