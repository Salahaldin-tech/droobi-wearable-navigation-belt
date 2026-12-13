import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/navigation_direction.dart';
import '../accessibility/feedback_service.dart';

/// Speaks the direction shown on the navigation screen when the user walks
/// without the belt, so the phone takes over as the source of guidance.
///
/// It is fed the same direction the screen displays (it calculates
/// nothing) and decides only *whether* to speak:
///
/// - a direction is spoken when it differs from the last one spoken, so
///   repeated GPS updates with an unchanged direction stay silent;
/// - updates without a direction (calculating, GPS lost, recovering) are
///   ignored and do not reset that memory, so returning to the same
///   direction after them is not repeated;
/// - each new direction is said [repeats] times in a single utterance, so
///   the repeat cannot be cut off by the app's own next announcement;
/// - speech is never awaited: [update] returns at once and never throws, so
///   navigation updates are not delayed by speech.
///
/// Directions use [AnnouncementPriority.low]: they never talk over a safety
/// alert, while a newer direction replaces an older one still being spoken.
class SpokenDirectionAnnouncer {
  SpokenDirectionAnnouncer({
    required FeedbackService Function() feedback,
    this.repeats = 2,
  })  : assert(repeats >= 1),
        _feedback = feedback;

  /// Resolved only when something is spoken, so belt navigation never
  /// creates or touches the speech service through this class.
  final FeedbackService Function() _feedback;

  final int repeats;

  NavigationDirection? _lastSpoken;

  /// The last direction spoken since the last [reset], if any.
  @visibleForTesting
  NavigationDirection? get lastSpoken => _lastSpoken;

  /// Forgets the last direction, so the next one is spoken as the initial
  /// direction of a (re)started trip.
  void reset() => _lastSpoken = null;

  /// Reports the direction currently displayed.
  ///
  /// [enabled] is true only while navigating without the belt; when false
  /// nothing is spoken and nothing is remembered. [describe] gives the
  /// words for a direction, in the screen's language. Returns whether an
  /// announcement was started.
  bool update({
    required bool enabled,
    required NavigationDirection? direction,
    required String Function(NavigationDirection direction) describe,
  }) {
    if (!enabled || direction == null || direction == _lastSpoken) {
      return false;
    }
    _lastSpoken = direction;
    final words = describe(direction);
    final message = List.filled(repeats, '$words.').join(' ');
    unawaited(_speak(message));
    return true;
  }

  Future<void> _speak(String message) async {
    try {
      await _feedback().announce(
        message,
        priority: AnnouncementPriority.low,
      );
    } catch (error) {
      debugPrint('Spoken directions: announcement failed: $error');
    }
  }
}
