
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/enums/belt_connection_state.dart';
import '../../core/navigation/walking_estimate.dart';
import '../../models/completed_trip.dart';
import '../../models/lat_lon.dart';
import '../../models/navigation_direction.dart';
import '../../services/guidance/spoken_direction_announcer.dart';
import '../../services/navigation/navigation_service.dart';
import '../../services/safety/navigation_safety_controller.dart';
import '../../services/safety/safety_requirement.dart';
import '../../widgets/page_header.dart';
import '../../widgets/page_help_button.dart';
import '../../state/belt_connection_notifier.dart';
import '../../state/navigation_notifier.dart';
import '../../state/navigation_safety_notifier.dart';
import '../../state/trip_history_notifier.dart';
import '../../state/voice_command_notifier.dart' show feedbackServiceProvider;

import '../../core/theme/app_colors.dart';
import '../../l10n/l10n.dart';
import 'safety/safety_alert_dialog.dart';
import 'safety/safety_checklist_panel.dart';
import 'safety/safety_copy.dart';

class LiveNavigationScreen extends ConsumerStatefulWidget {
  const LiveNavigationScreen({
    super.key,
    required this.destination,
    this.campusNavigation = false,
    this.destinationCandidates,
    this.destinationName,
  });

  final LatLon destination;

  /// True only when navigation was launched from the University screen.
  final bool campusNavigation;

  /// Alternative OSM entrance nodes; the campus router chooses the
  /// reachable entrance with the shortest pedestrian route.
  final List<LatLon>? destinationCandidates;

  /// Name shown at the top of the screen. Display only; it is not passed to
  /// the navigation service.
  final String? destinationName;

  @override
  ConsumerState<LiveNavigationScreen> createState() =>
      _LiveNavigationScreenState();
}

// Screen palette, derived from the app's cream/brown brand colors. Text uses
// the darkest shades for strong contrast on the light surfaces.
abstract final class _NavColors {
  static const background = AppColors.cream;
  static final surface = AppColors.brown.shade50;
  static final outline = AppColors.brown.shade100;
  static final textStrong = AppColors.brown.shade900;
  static final textBody = AppColors.brown.shade800;
  static final textMuted = AppColors.brown.shade700;
  static final accent = AppColors.brown.shade700;
  static final warning = AppColors.brown.shade900;
}

class _LiveNavigationScreenState extends ConsumerState<LiveNavigationScreen>
    with WidgetsBindingObserver {
  StreamSubscription<NavigationSnapshot>? _navigationSubscription;

  /// Speaks the displayed direction when navigating without the belt.
  late final SpokenDirectionAnnouncer _directionAnnouncer =
      SpokenDirectionAnnouncer(
    feedback: () => ref.read(feedbackServiceProvider),
  );

  NavigationSnapshot _snapshot = const NavigationSnapshot(
    state: NavigationState.idle,
  );

  bool _starting = false;
  String? _errorMessage;

  // Navigation safety. Navigation starts only once the safety check passes
  // (or the user resumes after a pause); until then the checklist is shown.
  bool _navigationRequested = false;
  bool _safetyBusy = false;

  // Trip history (display/record only; no effect on navigation). A trip is
  // saved once per screen session, and only when this session was actively
  // navigating before the service confirmed arrival.
  final DateTime _sessionStartedAt = DateTime.now();
  bool _sawNavigating = false;
  bool _tripRecorded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runInitialSafetyCheck();
    });
  }

  /// Coming back from the system settings: check again, so a setting the
  /// user just fixed is picked up without an extra tap.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      ref.read(navigationSafetyProvider.notifier).refresh();
    }
  }

  // ===========================================================================
  // NAVIGATION SAFETY
  // ===========================================================================

  Future<void> _runInitialSafetyCheck() async {
    await ref.read(navigationSafetyProvider.notifier).refresh();
    if (!mounted) return;

    final safety = ref.read(navigationSafetyProvider);
    final issue = safety.firstIssue;
    if (issue == null) {
      _beginNavigation();
      return;
    }
    _alert(
      SafetyCopy.of(context)
          .beforeStartAnnouncement(issue, safety.statusOf(issue)),
      urgent: false,
    );
  }

  /// Starts navigation, or restarts it after a safety pause, and watches
  /// for hazards from now on.
  void _beginNavigation() {
    if (_starting) return;
    setState(() {
      _navigationRequested = true;
      _errorMessage = null;
    });
    // A (re)started trip announces its first direction again.
    _directionAnnouncer.reset();
    ref.read(navigationSafetyProvider.notifier).startMonitoring();
    _startNavigation();
  }

  void _onSafetyChanged(
    NavigationSafetyState? previous,
    NavigationSafetyState next,
  ) {
    final copy = SafetyCopy.of(context);
    final hazard = next.pausedBy;
    if (hazard != null && previous?.pausedBy == null) {
      _pauseForHazard(hazard, next.statusOf(hazard));
      return;
    }
    if (next.isPaused && next.isReady && !(previous?.isReady ?? false)) {
      _alert(copy.readyAgainAnnouncement, urgent: false);
    }
    if (next.gpsSignalLost && !(previous?.gpsSignalLost ?? false)) {
      _alert(copy.gpsSignalLostAnnouncement, urgent: false);
    }
  }

  Future<void> _pauseForHazard(
    SafetyRequirement hazard,
    RequirementStatus status,
  ) async {
    // Stop guidance first: the belt receives STOP instead of a direction
    // that may no longer be valid.
    unawaited(ref.read(navigationServiceProvider).stop());
    _alert(SafetyCopy.of(context).pausedAnnouncement(hazard));

    final fix = await showSafetyAlertDialog(
      context,
      requirement: hazard,
      status: status,
    );
    if (fix && mounted) await _resolveSafety(hazard);
  }

  Future<void> _resolveSafety(SafetyRequirement requirement) =>
      _whileSafetyBusy(
        () => ref.read(navigationSafetyProvider.notifier).resolve(requirement),
      );

  Future<void> _recheckSafety() => _whileSafetyBusy(
        () => ref.read(navigationSafetyProvider.notifier).refresh(),
      );

  void _skipBelt() => ref.read(navigationSafetyProvider.notifier).skipBelt();

  Future<void> _whileSafetyBusy(Future<void> Function() action) async {
    setState(() => _safetyBusy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _safetyBusy = false);
    }
  }

  void _alert(String message, {bool urgent = true}) {
    unawaited(ref.read(safetyAlerterProvider).alert(message, urgent: urgent));
  }

  /// Without the belt the phone is the source of guidance: the direction
  /// shown on screen is also spoken, once per change (twice in a row). The
  /// announcer only compares the direction with the last one spoken and
  /// never waits for speech, so it adds nothing noticeable to an update.
  void _speakDirectionWithoutBelt(NavigationSnapshot snapshot) {
    final safety = ref.read(navigationSafetyProvider);
    _directionAnnouncer.update(
      enabled: safety.beltSkipped &&
          !safety.isPaused &&
          snapshot.state == NavigationState.navigating,
      direction: snapshot.direction,
      describe: _spokenDirectionText,
    );
  }

  /// The displayed direction in words for speech and screen readers (the
  /// display is upper-case, which some speech engines spell out).
  String _spokenDirectionText(NavigationDirection? direction) =>
      _directionText(direction).toLowerCase();

  Future<void> _startNavigation() async {
    if (_starting) {
      return;
    }

    _starting = true;

    final navigationService =
        ref.read(navigationServiceProvider);

    _navigationSubscription?.cancel();

    _navigationSubscription =
        navigationService.snapshots.listen(
      (snapshot) {
        if (!mounted) {
          return;
        }

        ref
            .read(navigationSafetyProvider.notifier)
            .reportNavigationState(snapshot.state);

        setState(() {
          _snapshot = snapshot;

          if (snapshot.errorMessage != null) {
            _errorMessage = snapshot.errorMessage;
          } else if (snapshot.state ==
              NavigationState.navigating) {
            _errorMessage = null;
          }
        });

        _recordTripIfArrived(snapshot);
        _speakDirectionWithoutBelt(snapshot);
      },
      onError: (Object error) {
        if (!mounted) {
          return;
        }

        setState(() {
          _errorMessage = error.toString();
        });
      },
    );

    try {
      await navigationService.start(
        destination: widget.destination,
        destinationCandidates: widget.destinationCandidates,
        campusNavigation: widget.campusNavigation,
      );
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _errorMessage = error.toString();
      });
    } finally {
      _starting = false;
    }
  }

  /// Saves this trip to History when the navigation service confirms
  /// arrival. Stopped, cancelled or interrupted trips never reach the
  /// arrived state, so they are never saved. Failures here must never
  /// affect navigation, so they are only logged.
  void _recordTripIfArrived(NavigationSnapshot snapshot) {
    if (snapshot.state == NavigationState.navigating) {
      _sawNavigating = true;
      return;
    }
    if (snapshot.state != NavigationState.arrived ||
        !_sawNavigating ||
        _tripRecorded) {
      return;
    }
    _tripRecorded = true;

    final destination = widget.destination;
    final trip = CompletedTrip(
      id: '${_sessionStartedAt.microsecondsSinceEpoch}'
          '@${destination.latitude},${destination.longitude}',
      destinationName: widget.destinationName?.trim() ?? '',
      completedAt: DateTime.now(),
      campus: widget.campusNavigation,
      latitude: destination.latitude,
      longitude: destination.longitude,
    );
    try {
      ref.read(tripRecorderProvider).record(trip).catchError((Object error) {
        debugPrint('Trip history: could not save trip: $error');
      });
    } catch (error) {
      debugPrint('Trip history: could not save trip: $error');
    }
  }

  Future<void> _stopNavigation() async {
    final navigationService =
        ref.read(navigationServiceProvider);

    await navigationService.stop();

    if (!mounted) {
      return;
    }

    Navigator.of(context).pop();
  }

  Future<bool> _handleBack() async {
    final navigationService =
        ref.read(navigationServiceProvider);

    await navigationService.stop();

    return true;
  }

  IconData _directionIcon(
    NavigationDirection? direction,
  ) {
    switch (direction) {
      case NavigationDirection.forward:
        return Icons.arrow_upward;

      case NavigationDirection.forwardRight:
        return Icons.north_east;

      case NavigationDirection.right:
        return Icons.arrow_forward;

      case NavigationDirection.backRight:
        return Icons.south_east;

      case NavigationDirection.back:
        return Icons.arrow_downward;

      case NavigationDirection.backLeft:
        return Icons.south_west;

      case NavigationDirection.left:
        return Icons.arrow_back;

      case NavigationDirection.forwardLeft:
        return Icons.north_west;

      case null:
        return Icons.navigation;
    }
  }

  String _directionText(
    NavigationDirection? direction,
  ) {
    switch (direction) {
      case NavigationDirection.forward:
        return context.tr('FORWARD', 'إلى الأمام');

      case NavigationDirection.forwardRight:
        return context.tr('FORWARD RIGHT', 'إلى الأمام يمينًا');

      case NavigationDirection.right:
        return context.tr('RIGHT', 'يمينًا');

      case NavigationDirection.backRight:
        return context.tr('BACK RIGHT', 'إلى الخلف يمينًا');

      case NavigationDirection.back:
        return context.tr('BACK', 'إلى الخلف');

      case NavigationDirection.backLeft:
        return context.tr('BACK LEFT', 'إلى الخلف يسارًا');

      case NavigationDirection.left:
        return context.tr('LEFT', 'يسارًا');

      case NavigationDirection.forwardLeft:
        return context.tr('FORWARD LEFT', 'إلى الأمام يسارًا');

      case null:
        return context.tr('CALCULATING', 'جارٍ الحساب');
    }
  }

  String _stateText(NavigationState state) {
    switch (state) {
      case NavigationState.idle:
        return context.tr('Ready', 'جاهز');

      case NavigationState.starting:
        return context.tr('Preparing route…', 'جارٍ تجهيز المسار…');

      case NavigationState.navigating:
        return context.tr('Navigating', 'الملاحة جارية');

      case NavigationState.gpsUnavailable:
        return context.tr('GPS signal unavailable', 'إشارة GPS غير متاحة');

      case NavigationState.routeUnavailable:
        return context.tr('Route unavailable', 'المسار غير متاح');

      case NavigationState.recovering:
        return context.tr('Finding your route again…', 'جارٍ استعادة المسار…');

      case NavigationState.arrived:
        return context.tr('You have arrived', 'لقد وصلت');

      case NavigationState.stopped:
        return context.tr('Navigation stopped', 'توقفت الملاحة');
    }
  }

  String _formatDistance(double? distance) => context.formatDistance(distance);

  // ===========================================================================
  // DISPLAY HELPERS (text only; no effect on navigation)
  // ===========================================================================

  String get _destinationLabel {
    final name = widget.destinationName?.trim();
    if (name != null && name.isNotEmpty) return name;
    return context.tr('Selected destination', 'الوجهة المحددة');
  }

  /// Remaining distance along the route; before the first progress update
  /// the full route length is the best available value.
  double? get _remainingMeters =>
      _snapshot.remainingMeters ?? _snapshot.route?.distanceMeters;

  String _approxDistanceText() {
    final meters = approximateDistanceMeters(_remainingMeters);
    if (meters == null) return '--';
    return '≈ ${_formatDistance(meters)}';
  }

  String _walkingTimeText({bool spoken = false}) {
    final minutes = estimatedWalkingMinutes(_remainingMeters);
    if (minutes == null) return '--';
    if (minutes == 0) return context.tr('Now', 'الآن');

    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    if (hours > 0) {
      final h = context.tr('$hours h', '$hours س');
      return rest == 0
          ? '≈ $h'
          : '≈ $h ${context.tr('$rest min', '$rest د')}';
    }
    if (spoken || context.isArabic) {
      return '≈ ${_minutesWords(minutes)}';
    }
    return '≈ $minutes min';
  }

  /// "5 minutes" / "٥ دقائق" style wording with Arabic plural forms.
  String _minutesWords(int minutes) {
    if (!context.isArabic) {
      return minutes == 1 ? '1 minute' : '$minutes minutes';
    }
    if (minutes == 1) return 'دقيقة واحدة';
    if (minutes == 2) return 'دقيقتان';
    if (minutes <= 10) return '$minutes دقائق';
    return '$minutes دقيقة';
  }

  // ===========================================================================
  // BUILD
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    ref.watch(beltNavigationBridgeProvider);
    final safety = ref.watch(navigationSafetyProvider);
    ref.listen<NavigationSafetyState>(
      navigationSafetyProvider,
      _onSafetyChanged,
    );
    // The safety checklist has its own belt row, so the belt bar is hidden
    // while it is shown, leaving room for its buttons.
    final showsSafetyChecklist = !_navigationRequested || safety.isPaused;

    final direction = _snapshot.direction;

    final isArrived =
        _snapshot.state == NavigationState.arrived;

    final isNavigating =
        _snapshot.state == NavigationState.navigating;

    final isStarting =
        _snapshot.state == NavigationState.starting;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) {
          return;
        }

        final shouldLeave = await _handleBack();

        if (shouldLeave && mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: _NavColors.background,
        appBar: AppBar(
          elevation: 0,
          scrolledUnderElevation: 0,
          backgroundColor: _NavColors.background,
          foregroundColor: _NavColors.textStrong,
          // Shared page title; it wraps instead of overflowing on narrow
          // screens or with large accessibility text sizes.
          titleSpacing: pageTitleSpacing(context),
          title: AppBarPageTitle(
            title: context.tr('Navigation', 'الملاحة'),
            help: const PageHelpButton(
              title: 'Navigation',
              titleAr: 'الملاحة',
              description:
                  'From top to bottom: a trip card with the navigation status, your destination, the approximate distance left and the estimated walking time; a belt status bar; the large direction arrow with its instruction in the middle; and a full-width button at the bottom.',
              descriptionAr:
                  'من الأعلى إلى الأسفل: بطاقة الرحلة وفيها حالة الملاحة والوجهة والمسافة المتبقية التقريبية ووقت المشي المتوقع، ثم شريط حالة الحزام، ثم سهم الاتجاه الكبير مع التعليمات في المنتصف، وزر بعرض الشاشة في الأسفل.',
              tips: [
                'At the top, the trip card reads your destination, about how far is left, and about how long it takes to walk. The walking time assumes a calm pace of about 0.9 m/s, typical for walking with a white cane, so it is an estimate.',
                'Below it, the belt bar tells you whether belt vibration guidance is available.',
                'In the middle, follow the large arrow and the instruction under it. If you leave the route, a warning appears in the trip card.',
                'At the bottom, tap Stop navigation to stop before arrival. When you arrive, the button changes to Done; tap it to finish.',
                'Before starting, Droobi checks location, Bluetooth and the belt, and shows one step at a time to fix anything missing. If location, Bluetooth or the belt is lost on the way, navigation pauses, the phone vibrates and speaks, and you can resume once it is fixed.',
              ],
              tipsAr: [
                'في الأعلى، تعرض بطاقة الرحلة الوجهة والمسافة المتبقية تقريبًا ووقت المشي المتوقع. يُحسب وقت المشي على أساس سرعة هادئة تقارب 0.9 م/ث، وهي سرعة معتادة عند المشي بالعصا البيضاء، لذلك فهو تقديري.',
                'أسفلها، يوضح شريط الحزام ما إذا كان الإرشاد بالاهتزاز متاحًا.',
                'في المنتصف، اتبع السهم الكبير والتعليمات أسفله. إذا خرجت عن المسار يظهر تنبيه في بطاقة الرحلة.',
                'في الأسفل، اضغط «إيقاف الملاحة» للتوقف قبل الوصول. عند الوصول يتغير الزر إلى «تم»؛ اضغطه للإنهاء.',
                'قبل البدء، يفحص دروبي الموقع والبلوتوث والحزام، ويعرض خطوة واحدة في كل مرة لإصلاح أي نقص. إذا فُقد الموقع أو البلوتوث أو الحزام أثناء الطريق، تتوقف الملاحة مؤقتًا ويهتز الهاتف وينطق تنبيهًا، ويمكنك الاستئناف بعد الإصلاح.',
              ],
              color: AppColors.brown,
            ),
          ),
          centerTitle: false,
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              16,
              4,
              16,
              16,
            ),
            child: Column(
              children: [
                // The cards scroll if a very small screen or large text needs
                // more room; the guidance sizes itself to the space left
                // below them, and the action button stays pinned.
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(child: _buildTripCard()),
                      const SliverToBoxAdapter(child: SizedBox(height: 6)),
                      if (!showsSafetyChecklist) ...[
                        SliverToBoxAdapter(
                          child: _buildBeltConnectionCard(
                            ref.watch(beltConnectionStateProvider).asData?.value ??
                                ref.read(beltConnectionServiceProvider).currentState,
                          ),
                        ),
                        const SliverToBoxAdapter(child: SizedBox(height: 4)),
                      ],
                      SliverLayoutBuilder(
                        builder: (context, constraints) {
                          // Height left for the guidance when scrolled to
                          // the top (stable while the user scrolls).
                          final availableHeight = (constraints
                                      .viewportMainAxisExtent -
                                  constraints.precedingScrollExtent)
                              .clamp(0.0, double.infinity);

                          return SliverToBoxAdapter(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: availableHeight,
                              ),
                              child: Center(
                                child: _buildNavigationContent(
                                  safety: safety,
                                  direction: direction,
                                  isArrived: isArrived,
                                  isNavigating: isNavigating,
                                  isStarting: isStarting,
                                  availableHeight: availableHeight,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _buildBottomControls(
                  isArrived: isArrived,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // TRIP CARD: status, destination, distance left, walking time
  // ===========================================================================

  String _tripStatusText() {
    final copy = SafetyCopy.of(context);
    if (ref.read(navigationSafetyProvider).isPaused) return copy.pausedPill;
    if (!_navigationRequested) return copy.statusPill;
    return _stateText(_snapshot.state);
  }

  Widget _buildTripCard() {
    final state = _tripStatusText();
    final distance = _approxDistanceText();
    final time = _walkingTimeText();
    final offRoute = _snapshot.isOffRoute &&
        _snapshot.distanceFromRouteMeters != null &&
        _snapshot.state == NavigationState.navigating;

    // One spoken summary for screen readers instead of many small pieces.
    final summary = [
      state,
      '${context.tr('Destination', 'الوجهة')}: $_destinationLabel',
      if (_remainingMeters != null) ...[
        context.tr(
          'About ${_formatDistance(approximateDistanceMeters(_remainingMeters))} left',
          'المتبقي حوالي ${_formatDistance(approximateDistanceMeters(_remainingMeters))}',
        ),
        context.tr(
          'About ${_walkingTimeText(spoken: true).replaceFirst('≈ ', '')} walking',
          'وقت المشي حوالي ${_walkingTimeText(spoken: true).replaceFirst('≈ ', '')}',
        ),
      ],
      if (offRoute) _offRouteText(),
    ].join('. ');

    return Semantics(
      container: true,
      label: summary,
      excludeSemantics: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        decoration: BoxDecoration(
          color: _NavColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _NavColors.outline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: _buildStatusPill(state)),
                if (_snapshot.accuracyMeters != null) ...[
                  const SizedBox(width: 8),
                  _buildGpsBadge(),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(top: 2, end: 8),
                  child: Icon(
                    Icons.place_rounded,
                    size: 22,
                    color: _NavColors.accent,
                  ),
                ),
                Expanded(
                  child: Text(
                    _destinationLabel,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 19,
                      height: 1.25,
                      fontWeight: FontWeight.w800,
                      color: _NavColors.textStrong,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _buildStat(
                    icon: Icons.route_rounded,
                    value: distance,
                    label: context.tr('Distance left', 'المسافة المتبقية'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildStat(
                    icon: Icons.directions_walk_rounded,
                    value: time,
                    label: context.tr('Walking time', 'وقت المشي'),
                  ),
                ),
              ],
            ),
            if (offRoute) ...[
              const SizedBox(height: 10),
              _buildOffRouteWarning(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStatusPill(String state) {
    final active = _snapshot.state == NavigationState.navigating;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? _NavColors.accent : AppColors.brown.shade100,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              active ? Icons.navigation_rounded : Icons.info_outline_rounded,
              size: 15,
              color: active ? AppColors.cream : _NavColors.textStrong,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                state,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: active ? AppColors.cream : _NavColors.textStrong,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGpsBadge() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.gps_fixed_rounded, size: 14, color: _NavColors.textMuted),
        const SizedBox(width: 4),
        Text(
          'GPS ±${_snapshot.accuracyMeters!.round()} ${context.metersUnit}',
          // Mixed Latin/number/unit text reads correctly only as LTR.
          textDirection: TextDirection.ltr,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: _NavColors.textMuted,
          ),
        ),
      ],
    );
  }

  Widget _buildStat({
    required IconData icon,
    required String value,
    required String label,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.cream,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, size: 22, color: _NavColors.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: _NavColors.textStrong,
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _NavColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _offRouteText() {
    final meters = _formatDistance(_snapshot.distanceFromRouteMeters);
    return context.tr(
      'You are off the route by $meters',
      'أنت خارج المسار بمسافة $meters',
    );
  }

  Widget _buildOffRouteWarning() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.brown.shade100,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _NavColors.warning, width: 1.5),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, size: 20, color: _NavColors.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _offRouteText(),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: _NavColors.warning,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // BELT STATUS
  // ===========================================================================

  Widget _buildBeltConnectionCard(BeltConnectionState state) {
    late final String title;
    late final String description;
    late final IconData icon;
    var connected = false;

    switch (state) {
      case BeltConnectionState.connected:
        title = context.tr('Belt connected', 'الحزام متصل');
        description = context.tr(
          'Belt vibration guidance is available.',
          'الإرشاد بالاهتزاز عبر الحزام متاح.',
        );
        icon = Icons.bluetooth_connected;
        connected = true;
        break;
      case BeltConnectionState.scanning:
        title = context.tr('Searching for belt', 'جارٍ البحث عن الحزام');
        description = context.tr(
          'Keep the belt switched on and nearby.',
          'أبقِ الحزام قيد التشغيل وقريبًا منك.',
        );
        icon = Icons.bluetooth_searching;
        break;
      case BeltConnectionState.connecting:
        title = context.tr('Connecting to belt', 'جارٍ الاتصال بالحزام');
        description = context.tr(
          'Establishing the Bluetooth connection.',
          'جارٍ إنشاء اتصال البلوتوث.',
        );
        icon = Icons.bluetooth_searching;
        break;
      case BeltConnectionState.reconnecting:
        title = context.tr('Bluetooth connection lost', 'انقطع اتصال البلوتوث');
        description = context.tr(
          'Trying to reconnect. Belt vibration is unavailable until it reconnects.',
          'جارٍ إعادة الاتصال. اهتزاز الحزام غير متاح حتى يعود الاتصال.',
        );
        icon = Icons.bluetooth_searching;
        break;
      case BeltConnectionState.disconnected:
      case BeltConnectionState.scanFailed:
        title = context.tr('Belt not connected', 'الحزام غير متصل');
        description = context.tr(
          'On-screen guidance continues; belt vibration is unavailable.',
          'تستمر الإرشادات على الشاشة، لكن اهتزاز الحزام غير متاح.',
        );
        icon = Icons.bluetooth_disabled;
        break;
    }

    return Semantics(
      container: true,
      label: '$title. $description',
      excludeSemantics: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: connected ? _NavColors.surface : AppColors.cream,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: connected ? _NavColors.outline : AppColors.brown.shade200,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: connected ? _NavColors.accent : AppColors.brown.shade100,
              ),
              child: Icon(
                icon,
                size: 18,
                color: connected ? AppColors.cream : _NavColors.textStrong,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: _NavColors.textStrong,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    description,
                    style: TextStyle(
                      color: _NavColors.textBody,
                      fontSize: 12,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Field-test diagnostics for the V5 engine (debug builds only).
  String _engineDebugLine() {
    final s = _snapshot;
    final parts = <String>[
      if (s.remainingMeters != null)
        'left ${s.remainingMeters!.round()} m',
      if (s.distanceToNextTurnMeters != null && s.nextTurnAngleDegrees != null)
        'turn ${s.nextTurnAngleDegrees! > 0 ? 'R' : 'L'}'
            '${s.nextTurnAngleDegrees!.abs().round()}° in '
            '${s.distanceToNextTurnMeters!.round()} m',
      if (s.headingSource != null) 'hdg ${s.headingSource!.name}',
      if (s.courseOffsetDegrees != null)
        'cal ${s.courseOffsetDegrees!.toStringAsFixed(0)}°',
      if (s.route?.destinationSnapMeters != null)
        'end snap ${s.route!.destinationSnapMeters!.toStringAsFixed(1)} m',
      if (s.isOffRoute) 'OFF ROUTE',
    ];
    return parts.isEmpty ? 'engine: waiting' : parts.join(' · ');
  }

  // ===========================================================================
  // GUIDANCE AREA
  // ===========================================================================

  Widget _buildNavigationContent({
    required NavigationSafetyState safety,
    required NavigationDirection? direction,
    required bool isArrived,
    required bool isNavigating,
    required bool isStarting,
    required double availableHeight,
  }) {
    if (!_navigationRequested && !safety.checked) {
      return _buildLoadingState(
        label: SafetyCopy.of(context).checkingTitle,
      );
    }

    if (!_navigationRequested || safety.isPaused) {
      return SafetyChecklistPanel(
        safety: safety,
        busy: _safetyBusy || _starting,
        onResolve: _resolveSafety,
        onSkipBelt: _skipBelt,
        onRecheck: _recheckSafety,
        onStart: _beginNavigation,
      );
    }

    if (_errorMessage != null &&
        _snapshot.state != NavigationState.navigating) {
      return _buildErrorState();
    }

    if (isArrived) {
      return _buildArrivedState();
    }

    if (isStarting ||
        _snapshot.state == NavigationState.recovering) {
      return _buildLoadingState();
    }

    return _buildDirectionState(
      direction: direction,
      isNavigating: isNavigating,
      availableHeight: availableHeight,
    );
  }

  Widget _buildDirectionState({
    required NavigationDirection? direction,
    required bool isNavigating,
    required double availableHeight,
  }) {
    final icon = _directionIcon(direction);
    final text = _directionText(direction);

    // Size the direction circle to the space available instead of a fixed
    // 220px: keep room for the text lines (which grow with the system text
    // size) and the gaps, then clamp between a legible minimum and the
    // original maximum. Narrow screens are limited by width as well.
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final compact = availableHeight < 420;
    final gap = compact ? 12.0 : 24.0;
    final reservedForText = 150 * textScale + 2 * gap + 20;
    final maxByWidth = MediaQuery.sizeOf(context).width * 0.6;
    final circleSize = (availableHeight - reservedForText)
        .clamp(96.0, 220.0)
        .clamp(96.0, maxByWidth < 96 ? 96.0 : maxByWidth)
        .toDouble();

    // Screen readers get the heading, arrow and direction as one item,
    // e.g. "Next direction: left". It is not a live region: without the
    // belt the direction is already spoken, and a second voice would talk
    // over it on every change.
    final directionLabel = isNavigating
        ? '${context.tr('Next direction', 'الاتجاه التالي')}: '
            '${_spokenDirectionText(direction)}'
        : context.tr('Waiting to start', 'بانتظار بدء الملاحة');

    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Semantics(
          container: true,
          label: directionLabel,
          excludeSemantics: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isNavigating
                    ? context.tr('NEXT DIRECTION', 'الاتجاه التالي')
                    : context.tr('WAITING TO START', 'بانتظار بدء الملاحة'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: context.letterSpacing(1.6),
                  color: _NavColors.textMuted,
                ),
              ),
              SizedBox(height: gap),
              // Direction arrow: unchanged from the previous design (same circle,
              // colors, size formula, icons and transition).
              _buildDirectionArrow(
                direction: direction,
                icon: icon,
                circleSize: circleSize,
              ),
              SizedBox(height: gap),
              AnimatedSwitcher(
                duration: const Duration(
                  milliseconds: 250,
                ),
                child: Text(
                  text,
                  key: ValueKey(text),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        color: _NavColors.textStrong,
                      ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _buildGuidanceDetails(),
        if (kDebugMode) ...[
          const SizedBox(height: 6),
          Text(
            _engineDebugLine(),
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontSize: 10,
              color: _NavColors.textMuted,
            ),
          ),
        ],
      ],
    );
  }

  /// The direction arrow exactly as before the redesign: circle, colors,
  /// border, icon size ratio, never-mirrored icon and transition.
  Widget _buildDirectionArrow({
    required NavigationDirection? direction,
    required IconData icon,
    required double circleSize,
  }) {
    return AnimatedSwitcher(
      duration: const Duration(
        milliseconds: 300,
      ),
      transitionBuilder: (
        Widget child,
        Animation<double> animation,
      ) {
        return ScaleTransition(
          scale: animation,
          child: FadeTransition(
            opacity: animation,
            child: child,
          ),
        );
      },
      child: Container(
        key: ValueKey(direction),
        width: circleSize,
        height: circleSize,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.brown.shade50,
          border: Border.all(
            color: AppColors.brown.shade100,
            width: 3,
          ),
        ),
        // The arrow shows a physical direction (left/right of the
        // walker), so it must never be mirrored by the RTL layout.
        child: Center(
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Icon(
              icon,
              size: circleSize * 140 / 220,
              color: AppColors.brown.shade600,
            ),
          ),
        ),
      ),
    );
  }

  /// Small secondary facts under the instruction (angle, heading, distance
  /// from the route line), shown as chips.
  Widget _buildGuidanceDetails() {
    final chips = <Widget>[
      if (_snapshot.relativeAngle != null)
        _detailChip(
          context.tr('Turn angle', 'زاوية الاتجاه'),
          '${_snapshot.relativeAngle!.toStringAsFixed(0)}°',
        ),
      if (_snapshot.heading != null)
        _detailChip(
          context.tr('Heading', 'اتجاهك'),
          '${_snapshot.heading!.toStringAsFixed(0)}°',
        ),
      if (_snapshot.distanceFromRouteMeters != null)
        _detailChip(
          context.tr('From route', 'عن المسار'),
          _formatDistance(_snapshot.distanceFromRouteMeters),
        ),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: chips,
    );
  }

  Widget _detailChip(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: _NavColors.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _NavColors.outline),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$label '),
            TextSpan(
              text: value,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ],
        ),
        style: TextStyle(fontSize: 12, color: _NavColors.textBody),
      ),
    );
  }

  Widget _buildLoadingState({String? label}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 44,
          height: 44,
          child: CircularProgressIndicator(
            strokeWidth: 4,
            color: _NavColors.accent,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          label ?? _stateText(_snapshot.state),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: _NavColors.textStrong,
          ),
        ),
      ],
    );
  }

  Widget _buildArrivedState() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 120,
          height: 120,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _NavColors.surface,
            border: Border.all(color: _NavColors.outline, width: 3),
          ),
          child: Icon(
            Icons.check_rounded,
            size: 72,
            color: _NavColors.accent,
          ),
        ),
        const SizedBox(height: 20),
        Text(
          context.tr('You have arrived', 'لقد وصلت'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: _NavColors.textStrong,
              ),
        ),
        const SizedBox(height: 6),
        Text(
          _destinationLabel,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: _NavColors.textBody,
          ),
        ),
      ],
    );
  }

  Widget _buildErrorState() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.brown.shade100,
            ),
            child: Icon(
              Icons.error_outline_rounded,
              size: 56,
              color: _NavColors.warning,
            ),
          ),
          const SizedBox(height: 18),
          ..._errorTexts(_errorMessage ?? 'Navigation error'),
          if (_canRetry) ...[
            const SizedBox(height: 24),
            _buildRetryButton(),
          ],
        ],
      ),
    );
  }

  /// Retrying is offered only when starting the trip failed (no GPS fix,
  /// no route, routing server unreachable). The service has then ended the
  /// session; other error states recover on their own.
  bool get _canRetry =>
      !_starting && _snapshot.state == NavigationState.routeUnavailable;

  /// Starts the same trip again on this screen. Goes through the same path
  /// as Start and Resume, so safety monitoring is switched back on (a failed
  /// start switches it off); an unsafe phone pauses the retry at once.
  void _retryNavigation() => _beginNavigation();

  Widget _buildRetryButton() {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton(
        onPressed: _retryNavigation,
        style: ElevatedButton.styleFrom(
          backgroundColor: _NavColors.accent,
          foregroundColor: AppColors.cream,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.refresh_rounded, size: 24),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                context.tr('Try again', 'حاول مرة أخرى'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Error text in the active language. Known service messages are
  /// translated; an unknown technical message in Arabic mode gets a clear
  /// Arabic summary with the original detail shown underneath.
  List<Widget> _errorTexts(String message) {
    final mainStyle = TextStyle(
      fontSize: 17,
      height: 1.35,
      fontWeight: FontWeight.w700,
      color: _NavColors.textStrong,
    );
    final translated = context.localizeMessage(message);
    if (!context.isArabic || translated != message) {
      return [
        Text(translated, textAlign: TextAlign.center, style: mainStyle),
      ];
    }
    return [
      Text(
        'تعذّرت متابعة الملاحة.',
        textAlign: TextAlign.center,
        style: mainStyle,
      ),
      const SizedBox(height: 8),
      Text(
        message,
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        style: TextStyle(fontSize: 13, color: _NavColors.textBody),
      ),
    ];
  }

  // ===========================================================================
  // ACTION BUTTON
  // ===========================================================================

  Widget _buildBottomControls({
    required bool isArrived,
  }) {
    final label = isArrived
        ? context.tr('Done', 'تم')
        : context.tr('Stop navigation', 'إيقاف الملاحة');

    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton(
        onPressed: _stopNavigation,
        style: ElevatedButton.styleFrom(
          backgroundColor: _NavColors.textStrong,
          foregroundColor: AppColors.cream,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isArrived ? Icons.check_rounded : Icons.stop_rounded,
              size: 24,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _navigationSubscription?.cancel();
    super.dispose();
  }
}
