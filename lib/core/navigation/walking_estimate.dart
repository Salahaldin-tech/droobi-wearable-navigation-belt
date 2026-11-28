/// Display-only estimates for the Live Navigation screen: approximate
/// remaining distance and walking time. Nothing here is used for routing,
/// guidance or belt feedback.
///
/// ## Assumed walking speed
///
/// [blindPedestrianWalkingSpeedMps] = **0.9 m/s** (about 3.2 km/h).
///
/// This is the average walking speed reported for blind travelers using a
/// long white cane on clear routes without obstacles:
///
/// > "On ideal controlled routes with no obstacles, blind travelers walked
/// > more slowly with white canes (0.9 m/s) [12,19] than guide dogs
/// > (1.45 m/s) [7] or sighted guides (1.8 m/s) [9]."
///
/// Source: M. M. Skovfoged, A. S. Rasmussen, D. Kirsh, H. Knoche (2022).
/// "The Cost of Knowing: How Obstacle Alerts Reduce Walking Speeds of
/// Augmented White Cane Users". Proceedings of the ACM on Human-Computer
/// Interaction 6 (MHCI), Article 192. https://doi.org/10.1145/3546727
///
/// The primary studies it cites for 0.9 m/s:
/// - [12] R. W. Emerson, D. S. Kim, K. Naghshineh, K. R. Myers (2019).
///   "Biomechanics of Long Cane Use". Journal of Visual Impairment &
///   Blindness 113(3), 235–247. https://doi.org/10.1177/0145482X19854928
/// - [19] J. T. Johnson, B. F. Johnson, B. B. Blasch, W. De l'Aune (1998).
///   "Gait and Long Cane Kinematics: A Comparison of Sighted and Visually
///   Impaired Subjects". Journal of Orthopaedic & Sports Physical Therapy
///   27(2), 162–166. https://doi.org/10.2519/jospt.1998.27.2.162
///
/// For comparison, sighted adults typically walk at about 1.2–1.4 m/s.
/// The same paper reports slower speeds on obstacle courses (about
/// 0.3–0.6 m/s), so on crowded or obstacle-rich paths the real time may be
/// longer; the screen therefore labels the value as approximate.
///
/// The user's live GPS speed is deliberately not used: it is noisy at
/// walking pace and drops to zero whenever the user pauses.
///
/// ## Calculation
///
/// time (s) = remaining route distance (m) ÷ 0.9 m/s, rounded **up** to whole
/// minutes (minimum 1 minute while any distance remains), so the estimate
/// never promises an earlier arrival than the assumed pace allows.
library;

/// Average walking speed of a blind pedestrian with a long white cane on a
/// clear route, in meters per second. See the library documentation for the
/// source.
const double blindPedestrianWalkingSpeedMps = 0.9;

/// Estimated walking time in whole minutes for [remainingMeters] at
/// [blindPedestrianWalkingSpeedMps], rounded up. Returns null when the
/// distance is unknown, and 0 when there is no distance left.
int? estimatedWalkingMinutes(double? remainingMeters) {
  if (remainingMeters == null || remainingMeters.isNaN) return null;
  if (remainingMeters <= 0) return 0;
  final seconds = remainingMeters / blindPedestrianWalkingSpeedMps;
  return (seconds / 60).ceil();
}

/// [meters] rounded for display as an approximate distance: to the nearest
/// 5 m below 100 m, to the nearest 10 m below 1 km, and to the nearest
/// 100 m from 1 km up. Returns null when the distance is unknown.
double? approximateDistanceMeters(double? meters) {
  if (meters == null || meters.isNaN) return null;
  if (meters <= 0) return 0;
  final step = meters < 100
      ? 5.0
      : meters < 1000
          ? 10.0
          : 100.0;
  final rounded = (meters / step).round() * step;
  return rounded == 0 ? step : rounded;
}
