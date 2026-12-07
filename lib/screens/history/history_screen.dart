import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../l10n/l10n.dart';
import '../../models/completed_trip.dart';
import '../../state/trip_history_notifier.dart';
import '../../widgets/page_header.dart';
import '../../widgets/page_help_button.dart';
import '../destination/destination_search_screen.dart';
import '../navigation/live_navigation_screen.dart';

/// Completed trips, shown as used travel tickets (Droobi: "my paths"). Only
/// trips whose arrival was confirmed appear here; tapping one starts
/// navigation to the same place again.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(tripHistoryProvider);

    return Scaffold(
      backgroundColor: AppColors.cream,
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: AppColors.cream,
        foregroundColor: AppColors.brown.shade800,
        titleSpacing: pageTitleSpacing(context),
        centerTitle: false,
        title: AppBarPageTitle(
          title: context.tr('History', 'سجل الرحلات'),
          help: const PageHelpButton(
            title: 'History',
            titleAr: 'سجل الرحلات',
            description:
                'History lists the trips you completed, newest first, grouped by day. A trip is added only when you arrive at its destination; stopped or cancelled trips are not saved.',
            descriptionAr:
                'يعرض سجل الرحلات الرحلات التي أكملتها، الأحدث أولًا، مجمّعة حسب اليوم. تُضاف الرحلة فقط عند وصولك إلى وجهتها؛ ولا تُحفظ الرحلات التي أوقفتها أو ألغيتها.',
            tips: [
              'Your last arrival is shown first, in the large ticket. Older trips follow, grouped by day, each with the time you arrived.',
              'Tap a trip to start navigation to the same place again.',
              'A school icon means a University trip; a pin icon means any other destination.',
              'Your history stays on this phone for your account, even after closing the app.',
              'To delete one trip, tap Delete next to it. To delete everything, tap Delete all trips at the top. Both ask you to confirm first.',
            ],
            tipsAr: [
              'يظهر آخر وصول أولًا في البطاقة الكبيرة، ثم الرحلات الأقدم مجمّعة حسب اليوم مع وقت الوصول لكل رحلة.',
              'اضغط على أي رحلة لبدء التنقل إلى المكان نفسه مرة أخرى.',
              'أيقونة القبعة تعني رحلة داخل الجامعة، وأيقونة الدبوس تعني أي وجهة أخرى.',
              'يبقى السجل محفوظًا على هذا الهاتف لحسابك حتى بعد إغلاق التطبيق.',
              'لحذف رحلة واحدة، اضغط زر الحذف بجانبها. ولحذف كل شيء، اضغط «حذف كل الرحلات» في الأعلى. يُطلب منك التأكيد قبل الحذف في الحالتين.',
            ],
            color: AppColors.brown,
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: history.when(
          loading: () => Center(
            child: CircularProgressIndicator(color: AppColors.brown.shade700),
          ),
          error: (_, __) => _EmptyHistory(
            title: context.tr(
              'History could not be loaded',
              'تعذّر تحميل سجل الرحلات',
            ),
            body: context.tr(
              'Close and reopen the app to try again.',
              'أغلق التطبيق وافتحه من جديد للمحاولة مرة أخرى.',
            ),
          ),
          data: (trips) => trips.isEmpty
              ? _EmptyHistory(
                  title: context.tr(
                    'No completed trips yet',
                    'لا توجد رحلات مكتملة بعد',
                  ),
                  body: context.tr(
                    'When you arrive at a destination, the trip is saved here with its date and time.',
                    'عند وصولك إلى وجهة، تُحفظ الرحلة هنا مع تاريخها ووقتها.',
                  ),
                  showSearchAction: true,
                )
              : _TripTickets(trips: trips),
        ),
      ),
    );
  }
}

// ============================================================================
// DATE / TIME WORDING (Western digits, matching the rest of the app)
// ============================================================================

const _monthsEn = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const _monthsAr = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];
const _weekdaysEn = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _weekdaysAr = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

String _dayHeading(BuildContext context, DateTime day, DateTime now) {
  final today = _day(now);
  if (day == today) return context.tr('Today', 'اليوم');
  if (day == today.subtract(const Duration(days: 1))) {
    return context.tr('Yesterday', 'أمس');
  }
  final ar = context.isArabic;
  final weekday = (ar ? _weekdaysAr : _weekdaysEn)[day.weekday - 1];
  final month = (ar ? _monthsAr : _monthsEn)[day.month - 1];
  final year = day.year == today.year ? '' : ' ${day.year}';
  return ar
      ? '$weekday ${day.day} $month$year'
      : '$weekday, ${day.day} $month$year';
}

String _time(BuildContext context, DateTime t) {
  if (MediaQuery.alwaysUse24HourFormatOf(context)) {
    return '${t.hour.toString().padLeft(2, '0')}:'
        '${t.minute.toString().padLeft(2, '0')}';
  }
  final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final minute = t.minute.toString().padLeft(2, '0');
  final pm = t.hour >= 12;
  return context.isArabic
      ? '$hour:$minute ${pm ? 'م' : 'ص'}'
      : '$hour:$minute ${pm ? 'PM' : 'AM'}';
}

String _tripCount(BuildContext context, int n) {
  if (!context.isArabic) {
    return n == 1
        ? 'You have completed 1 trip.'
        : 'You have completed $n trips.';
  }
  if (n == 1) return 'أكملت رحلة واحدة.';
  if (n == 2) return 'أكملت رحلتين.';
  if (n <= 10) return 'أكملت $n رحلات.';
  return 'أكملت $n رحلة.';
}

String _nameOf(BuildContext context, CompletedTrip trip) =>
    trip.destinationName.isNotEmpty
        ? trip.destinationName
        : context.tr('Destination', 'وجهة');

// ============================================================================
// TICKETS
// Each completed trip is a used travel ticket. The newest one is the large
// "Last arrival" ticket (the trip people most often repeat); older trips are
// smaller paper tickets grouped by day, with a time stub torn off along a
// perforation. Tapping any ticket starts navigation there again.
// ============================================================================

/// Colors used by the tickets: Droobi's cream and browns only (no near-black).
abstract final class _Ink {
  static const Color paper = Color(0xFFEDE4DE); // brown 100
  static const Color edge = Color(0xFFDCCBC0); // brown 200
  static const Color accent = Color(0xFF896E5F); // brown 500 (large type)
  static const Color soft = Color(0xFF755D50); // brown 600
  static const Color body = Color(0xFF624D42); // brown 700
  static const Color strong = Color(0xFF4E3E35); // brown 800
}

String _placeKind(BuildContext context, CompletedTrip trip) => trip.campus
    ? context.tr('University', 'الجامعة')
    : context.tr('Destination', 'وجهة');

/// "Gate 3, Today, 2:32 PM": used by the delete button and its dialog.
String _shortDescription(
  BuildContext context,
  CompletedTrip trip,
  String dayLabel,
) {
  final name = _nameOf(context, trip);
  final time = _time(context, trip.completedAt);
  return context.isArabic
      ? '$name، $dayLabel، $time'
      : '$name, $dayLabel, $time';
}

/// Starts navigation to the trip's destination again, through the same
/// navigation screen used by Search, Favorites and University.
void _goAgain(BuildContext context, CompletedTrip trip) {
  final destination = trip.destination;
  if (destination == null) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(context.tr(
          'This trip has no saved location, so it cannot be opened again.',
          'لا يوجد موقع محفوظ لهذه الرحلة، لذلك لا يمكن فتحها مرة أخرى.',
        )),
      ));
    return;
  }
  final name = trip.destinationName.trim();
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => LiveNavigationScreen(
        destination: destination,
        // University trips use the campus navigation pipeline again.
        campusNavigation: trip.campus,
        // Display only: the name shown at the top of the screen.
        destinationName: name.isEmpty ? null : name,
      ),
    ),
  );
}

class _TripTickets extends ConsumerWidget {
  const _TripTickets({required this.trips});

  /// Newest first.
  final List<CompletedTrip> trips;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final latest = trips.first;

    // The rest, grouped by day (they arrive sorted newest first).
    final groups = <MapEntry<DateTime, List<CompletedTrip>>>[];
    for (final trip in trips.skip(1)) {
      final day = _day(trip.completedAt);
      if (groups.isEmpty || groups.last.key != day) {
        groups.add(MapEntry(day, [trip]));
      } else {
        groups.last.value.add(trip);
      }
    }

    return ListView(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 32),
      children: [
        Text(
          _tripCount(context, trips.length),
          style: const TextStyle(fontSize: 15, height: 1.4, color: _Ink.body),
        ),
        const SizedBox(height: 10),
        // Placed at the top, right after the summary, so it is one of the
        // first things a screen reader reaches.
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            onPressed: () => _deleteAll(context, ref),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: _Ink.strong,
              side: const BorderSide(color: _Ink.edge, width: 1.5),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              shape: const StadiumBorder(),
              textStyle: const TextStyle(
                fontFamily: 'IBMPlexSansArabic',
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            icon: const Icon(Icons.delete_sweep_outlined, size: 22),
            label: Text(context.tr('Delete all trips', 'حذف كل الرحلات')),
          ),
        ),
        const SizedBox(height: 22),
        _LatestTicket(
          trip: latest,
          dayLabel: _dayHeading(context, _day(latest.completedAt), now),
          onDelete: (description) =>
              _deleteOne(context, ref, latest, description),
        ),
        for (final group in groups) ...[
          const SizedBox(height: 30),
          Semantics(
            header: true,
            child: Text(
              _dayHeading(context, group.key, now),
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontSize: 24,
                    height: 1.2,
                    color: _Ink.soft,
                  ),
            ),
          ),
          const SizedBox(height: 12),
          for (final trip in group.value)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _TripTicket(
                key: ValueKey(trip.id),
                trip: trip,
                dayLabel: _dayHeading(context, group.key, now),
                onDelete: (description) =>
                    _deleteOne(context, ref, trip, description),
              ),
            ),
        ],
      ],
    );
  }
}

/// The delete button shown with each ticket: its own focusable control with
/// a full spoken label, so it is found by swiping through the list.
class _DeleteTripButton extends StatelessWidget {
  const _DeleteTripButton({
    required this.description,
    required this.onDelete,
    required this.color,
  });

  final String description;
  final void Function(String description) onDelete;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: context.tr(
        'Delete trip: $description',
        'حذف الرحلة: $description',
      ),
      // excludeSemantics drops the IconButton's own node, so the double-tap
      // action must be provided here.
      onTap: () => onDelete(description),
      excludeSemantics: true,
      child: IconButton(
        onPressed: () => onDelete(description),
        tooltip: context.tr('Delete trip', 'حذف الرحلة'),
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        icon: Icon(Icons.delete_outline_rounded, size: 24, color: color),
      ),
    );
  }
}

/// Screen-reader wrapper for a ticket: one button that reads the whole trip
/// and says what double-tapping does.
Widget _ticketSemantics({
  required BuildContext context,
  required String label,
  required VoidCallback onTap,
  required Widget child,
}) {
  return Semantics(
    container: true,
    button: true,
    label: label,
    onTap: onTap,
    onTapHint: context.tr('navigate there again', 'الانتقال إليها مرة أخرى'),
    excludeSemantics: true,
    child: child,
  );
}

class _LatestTicket extends StatelessWidget {
  const _LatestTicket({
    required this.trip,
    required this.dayLabel,
    required this.onDelete,
  });

  final CompletedTrip trip;
  final String dayLabel;
  final void Function(String description) onDelete;

  /// Height of the torn-off "Go again" stub at the bottom.
  static const double _stub = 58;

  @override
  Widget build(BuildContext context) {
    final name = _nameOf(context, trip);
    final time = _time(context, trip.completedAt);
    final shape = _TicketBorder(
      perforation: Axis.horizontal,
      offset: _stub,
      perforationColor: AppColors.cream.withValues(alpha: 0.55),
    );
    void open() => _goAgain(context, trip);

    return Stack(
      children: [
        _ticketSemantics(
          context: context,
          label: context.tr(
            'Last arrival: $name. ${_placeKind(context, trip)}. '
                '$dayLabel, arrived at $time.',
            'آخر وصول: $name. ${_placeKind(context, trip)}. '
                '$dayLabel، الوصول الساعة $time.',
          ),
          onTap: open,
          child: Material(
            color: _Ink.soft,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: open,
              customBorder: shape,
              splashColor: AppColors.cream.withValues(alpha: 0.14),
              highlightColor: AppColors.cream.withValues(alpha: 0.08),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    // The end side leaves room for the delete button.
                    padding:
                        const EdgeInsetsDirectional.fromSTEB(22, 20, 60, 22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              trip.campus
                                  ? Icons.school_rounded
                                  : Icons.place_rounded,
                              size: 18,
                              color: AppColors.cream,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                context.tr('Last arrival', 'آخر وصول'),
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.cream,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          name,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.titleLarge?.copyWith(
                                    fontSize: 28,
                                    height: 1.15,
                                    color: AppColors.cream,
                                  ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.isArabic
                              ? '$dayLabel، $time'
                              : '$dayLabel, $time',
                          style: const TextStyle(
                            fontSize: 16,
                            color: AppColors.cream,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: _stub,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 22),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.near_me_rounded,
                            size: 22,
                            color: AppColors.cream,
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              context.tr('Go again', 'اذهب مرة أخرى'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: AppColors.cream,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        PositionedDirectional(
          top: 6,
          end: 6,
          child: _DeleteTripButton(
            description: _shortDescription(context, trip, dayLabel),
            onDelete: onDelete,
            color: AppColors.cream,
          ),
        ),
      ],
    );
  }
}

class _TripTicket extends StatelessWidget {
  const _TripTicket({
    super.key,
    required this.trip,
    required this.dayLabel,
    required this.onDelete,
  });

  final CompletedTrip trip;
  final String dayLabel;
  final void Function(String description) onDelete;

  /// Width of the time stub at the start side.
  static const double _stub = 84;

  @override
  Widget build(BuildContext context) {
    final name = _nameOf(context, trip);
    final time = _time(context, trip.completedAt);
    final (clock, suffix) = _timeParts(context, trip.completedAt);
    const shape = _TicketBorder(
      perforation: Axis.vertical,
      offset: _stub,
      side: BorderSide(color: _Ink.edge, width: 1.5),
      perforationColor: _Ink.edge,
    );
    void open() => _goAgain(context, trip);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: _ticketSemantics(
            context: context,
            label: context.tr(
              '$name. ${_placeKind(context, trip)}. '
                  '$dayLabel, arrived at $time.',
              '$name. ${_placeKind(context, trip)}. '
                  '$dayLabel، الوصول الساعة $time.',
            ),
            onTap: open,
            child: Material(
              color: _Ink.paper,
              shape: shape,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: open,
                customBorder: shape,
                splashColor: _Ink.accent.withValues(alpha: 0.16),
                highlightColor: _Ink.accent.withValues(alpha: 0.08),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 76),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Time stub.
                        SizedBox(
                          width: _stub,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 12),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    clock,
                                    textDirection: TextDirection.ltr,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge
                                        ?.copyWith(
                                          fontSize: 24,
                                          height: 1.1,
                                          color: _Ink.body,
                                        ),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (suffix.isNotEmpty) ...[
                                      Text(
                                        suffix,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: _Ink.soft,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    Icon(
                                      trip.campus
                                          ? Icons.school_rounded
                                          : Icons.place_rounded,
                                      size: 15,
                                      color: _Ink.soft,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Destination.
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsetsDirectional.fromSTEB(
                                16, 12, 10, 12),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    height: 1.3,
                                    fontWeight: FontWeight.w700,
                                    color: _Ink.strong,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Same arrow as "Go again" on the large ticket.
                        const Padding(
                          padding: EdgeInsetsDirectional.only(end: 16),
                          child: Center(
                            child: Icon(
                              Icons.near_me_outlined,
                              size: 20,
                              color: _Ink.soft,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        _DeleteTripButton(
          description: _shortDescription(context, trip, dayLabel),
          onDelete: onDelete,
          color: _Ink.body,
        ),
      ],
    );
  }
}

/// "2:32" and "PM" (or "14:32" and "" in 24-hour mode).
(String, String) _timeParts(BuildContext context, DateTime t) {
  if (MediaQuery.alwaysUse24HourFormatOf(context)) {
    return (
      '${t.hour.toString().padLeft(2, '0')}:'
          '${t.minute.toString().padLeft(2, '0')}',
      '',
    );
  }
  final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final minute = t.minute.toString().padLeft(2, '0');
  final pm = t.hour >= 12;
  return (
    '$hour:$minute',
    context.isArabic ? (pm ? 'م' : 'ص') : (pm ? 'PM' : 'AM'),
  );
}

/// A ticket: rounded corners with two half-circle notches cut where the stub
/// is torn off, and a dashed perforation between them.
///
/// [Axis.vertical]: the perforation runs top to bottom, [offset] from the
/// start edge (mirrors in RTL). [Axis.horizontal]: it runs side to side,
/// [offset] above the bottom edge.
class _TicketBorder extends ShapeBorder {
  const _TicketBorder({
    required this.perforation,
    required this.offset,
    this.side = BorderSide.none,
    required this.perforationColor,
  });

  final Axis perforation;
  final double offset;
  final BorderSide side;
  final Color perforationColor;

  static const double _radius = 16;
  static const double _notch = 9;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.width);

  (Offset, Offset) _notchCenters(Rect rect, TextDirection? direction) {
    if (perforation == Axis.horizontal) {
      final y = rect.bottom - offset;
      return (Offset(rect.left, y), Offset(rect.right, y));
    }
    final x = direction == TextDirection.rtl
        ? rect.right - offset
        : rect.left + offset;
    return (Offset(x, rect.top), Offset(x, rect.bottom));
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final body = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(_radius)));
    final (a, b) = _notchCenters(rect, textDirection);
    final notches = Path()
      ..addOval(Rect.fromCircle(center: a, radius: _notch))
      ..addOval(Rect.fromCircle(center: b, radius: _notch));
    return Path.combine(PathOperation.difference, body, notches);
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect.deflate(side.width), textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style != BorderStyle.none && side.width > 0) {
      canvas.drawPath(
        getOuterPath(rect.deflate(side.width / 2),
            textDirection: textDirection),
        side.toPaint(),
      );
    }
    // Dashed perforation between the notches.
    final (a, b) = _notchCenters(rect, textDirection);
    final paint = Paint()
      ..color = perforationColor
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    const dash = 4.0;
    const gap = 5.0;
    if (perforation == Axis.horizontal) {
      for (var x = a.dx + _notch + 6; x < b.dx - _notch - 6; x += dash + gap) {
        canvas.drawLine(Offset(x, a.dy), Offset(x + dash, a.dy), paint);
      }
    } else {
      for (var y = a.dy + _notch + 5; y < b.dy - _notch - 5; y += dash + gap) {
        canvas.drawLine(Offset(a.dx, y), Offset(a.dx, y + dash), paint);
      }
    }
  }

  @override
  ShapeBorder scale(double t) => _TicketBorder(
        perforation: perforation,
        offset: offset * t,
        side: side.scale(t),
        perforationColor: perforationColor,
      );

  @override
  bool operator ==(Object other) =>
      other is _TicketBorder &&
      other.perforation == perforation &&
      other.offset == offset &&
      other.side == side &&
      other.perforationColor == perforationColor;

  @override
  int get hashCode => Object.hash(perforation, offset, side, perforationColor);
}

// ============================================================================
// DELETING
// Both actions ask for confirmation in a standard dialog (TalkBack moves
// focus into it and reads the title and message). The result is shown in a
// SnackBar, which TalkBack also reads.
// ============================================================================

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: AppColors.cream,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        title,
        style: TextStyle(
          fontFamily: 'IBMPlexSansArabic',
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: AppColors.brown.shade800,
        ),
      ),
      content: Text(
        message,
        style: TextStyle(
          fontSize: 16,
          height: 1.45,
          color: AppColors.brown.shade800,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          style: TextButton.styleFrom(
            minimumSize: const Size(64, 48),
            foregroundColor: AppColors.brown.shade800,
          ),
          child: Text(context.tr('Cancel', 'إلغاء')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: FilledButton.styleFrom(
            minimumSize: const Size(64, 48),
            backgroundColor: AppColors.brown.shade700,
            foregroundColor: AppColors.cream,
          ),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

void _showDone(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<void> _deleteOne(
  BuildContext context,
  WidgetRef ref,
  CompletedTrip trip,
  String description,
) async {
  final ok = await _confirm(
    context,
    title: context.tr('Delete this trip?', 'حذف هذه الرحلة؟'),
    message: context.tr(
      '$description will be removed from your history.',
      'ستُحذف رحلة $description من السجل.',
    ),
    confirmLabel: context.tr('Delete', 'حذف'),
  );
  if (!ok || !context.mounted) return;
  await ref.read(tripHistoryProvider.notifier).deleteTrip(trip.id);
  if (!context.mounted) return;
  _showDone(context, context.tr('Trip deleted', 'تم حذف الرحلة'));
}

Future<void> _deleteAll(BuildContext context, WidgetRef ref) async {
  final ok = await _confirm(
    context,
    title: context.tr('Delete all trips?', 'حذف كل الرحلات؟'),
    message: context.tr(
      'Every completed trip will be removed from your history. This cannot be undone.',
      'ستُحذف كل الرحلات المكتملة من السجل، ولا يمكن التراجع عن ذلك.',
    ),
    confirmLabel: context.tr('Delete all', 'حذف الكل'),
  );
  if (!ok || !context.mounted) return;
  await ref.read(tripHistoryProvider.notifier).deleteAll();
  if (!context.mounted) return;
  _showDone(context, context.tr('All trips deleted', 'تم حذف كل الرحلات'));
}

// ============================================================================
// EMPTY STATE: a trail with no stops yet
// ============================================================================

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory({
    required this.title,
    required this.body,
    this.showSearchAction = false,
  });

  final String title;
  final String body;
  final bool showSearchAction;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight - 48),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ExcludeSemantics(
                child: SizedBox(
                  width: 150,
                  height: 132,
                  child: CustomPaint(
                    painter: _EmptyTrailPainter(
                      trail: AppColors.brown.shade300,
                      pin: AppColors.brown,
                      ground: AppColors.brown.shade100,
                      // The path walks from the reading-start side.
                      mirrored: Directionality.of(context) == TextDirection.rtl,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Semantics(
                header: true,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontSize: 26,
                        height: 1.2,
                        color: AppColors.brown.shade800,
                      ),
                ),
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Text(
                  body,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.5,
                    color: AppColors.brown.shade700,
                  ),
                ),
              ),
              if (showSearchAction) ...[
                const SizedBox(height: 28),
                SizedBox(
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const DestinationSearchScreen(),
                        ),
                      );
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.brown.shade600,
                      foregroundColor: AppColors.cream,
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      textStyle: const TextStyle(
                        fontFamily: 'IBMPlexSansArabic',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    icon: const Icon(Icons.search_rounded),
                    label: Text(
                      context.tr('Search for a destination', 'ابحث عن وجهة'),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyTrailPainter extends CustomPainter {
  _EmptyTrailPainter({
    required this.trail,
    required this.pin,
    required this.ground,
    required this.mirrored,
  });

  final Color trail;
  final Color pin;
  final Color ground;
  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) {
    if (mirrored) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final w = size.width;
    final h = size.height;

    // Soft ground under the destination.
    canvas.drawOval(
      Rect.fromCenter(center: Offset(w * 0.74, h * 0.9), width: 56, height: 12),
      Paint()..color = ground,
    );

    // A winding dotted path from the bottom-start corner to the pin.
    final path = Path()
      ..moveTo(w * 0.06, h * 0.92)
      ..cubicTo(w * 0.30, h * 0.92, w * 0.10, h * 0.50, w * 0.40, h * 0.52)
      ..cubicTo(w * 0.62, h * 0.54, w * 0.58, h * 0.86, w * 0.74, h * 0.86);
    final dotPaint = Paint()..color = trail;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 9) {
        final p = metric.getTangentForOffset(d)!.position;
        canvas.drawCircle(p, 2.2, dotPaint);
      }
    }

    // An outlined pin: the destination that has not been reached yet.
    final tip = Offset(w * 0.74, h * 0.84);
    const r = 17.0;
    final head = Offset(tip.dx, tip.dy - 38);
    final pinPath = Path()
      ..moveTo(tip.dx, tip.dy)
      ..cubicTo(tip.dx - 6, tip.dy - 12, head.dx - r, head.dy + 10, head.dx - r,
          head.dy)
      ..arcToPoint(Offset(head.dx + r, head.dy),
          radius: const Radius.circular(r))
      ..cubicTo(
          head.dx + r, head.dy + 10, tip.dx + 6, tip.dy - 12, tip.dx, tip.dy)
      ..close();
    canvas.drawPath(
      pinPath,
      Paint()
        ..color = pin
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(
      head,
      5.5,
      Paint()
        ..color = pin
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(_EmptyTrailPainter old) =>
      old.trail != trail ||
      old.pin != pin ||
      old.ground != ground ||
      old.mirrored != mirrored;
}
