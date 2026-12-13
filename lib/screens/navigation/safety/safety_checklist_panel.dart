import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../services/safety/navigation_safety_controller.dart';
import '../../../services/safety/safety_requirement.dart';
import 'safety_copy.dart';

/// Colors of the safety UI, from the app's cream and brown brand palette.
abstract final class SafetyColors {
  static const background = AppColors.cream;
  static final surface = AppColors.brown.shade50;
  static final outline = AppColors.brown.shade100;
  static final strong = AppColors.brown.shade900;
  static final body = AppColors.brown.shade800;
  static final muted = AppColors.brown.shade600;
  static final accent = AppColors.brown.shade700;
}

/// Shown instead of the guidance before navigation starts (when something
/// is missing) and while it is paused for safety.
///
/// Lists every requirement with its live status and offers one clear next
/// step at a time, so the user is never left with several things to do.
class SafetyChecklistPanel extends StatelessWidget {
  const SafetyChecklistPanel({
    super.key,
    required this.safety,
    required this.onResolve,
    required this.onSkipBelt,
    required this.onRecheck,
    required this.onStart,
    this.busy = false,
  });

  final NavigationSafetyState safety;
  final ValueChanged<SafetyRequirement> onResolve;
  final VoidCallback onSkipBelt;
  final VoidCallback onRecheck;

  /// Starts navigation, or resumes it after a pause.
  final VoidCallback onStart;

  /// A fix or start is running; buttons are disabled meanwhile.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final copy = SafetyCopy.of(context);
    final next = safety.firstIssue;
    final nextStatus = next == null ? null : safety.statusOf(next);
    final nextAction = next == null ? null : copy.action(next, nextStatus!);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(safety: safety, copy: copy),
          const SizedBox(height: 16),
          // The next step comes first, so it is reached without scrolling;
          // the full checklist below is the overview.
          if (nextAction != null)
            _PanelButton(
              label: nextAction,
              icon: copy.icon(next!),
              onPressed: busy ? null : () => onResolve(next),
              filled: true,
            ),
          if (safety.canSkipBelt) ...[
            const SizedBox(height: 10),
            _PanelButton(
              label: copy.skipBeltButton,
              icon: Icons.phone_android_rounded,
              onPressed: busy ? null : onSkipBelt,
              filled: false,
            ),
            const SizedBox(height: 6),
            Text(
              copy.skipBeltHint,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: SafetyColors.muted),
            ),
          ],
          if (safety.isReady)
            _PanelButton(
              label: safety.isPaused ? copy.resumeButton : copy.startButton,
              icon: Icons.play_arrow_rounded,
              onPressed: busy ? null : onStart,
              filled: true,
            ),
          const SizedBox(height: 16),
          _ChecklistCard(safety: safety, copy: copy),
          if (!safety.isReady) ...[
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: busy ? null : onRecheck,
              style: TextButton.styleFrom(
                foregroundColor: SafetyColors.body,
                minimumSize: const Size.fromHeight(48),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              icon: const Icon(Icons.refresh_rounded),
              label: Text(copy.checkAgainButton),
            ),
          ],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.safety, required this.copy});

  final NavigationSafetyState safety;
  final SafetyCopy copy;

  @override
  Widget build(BuildContext context) {
    final paused = safety.pausedBy;
    final String title;
    final String subtitle;
    final IconData icon;
    if (paused != null) {
      title = copy.pausedTitle;
      subtitle = safety.isReady
          ? copy.readySubtitle
          : copy.pausedReason(paused);
      icon = Icons.pause_rounded;
    } else if (safety.isReady) {
      title = copy.readyTitle;
      subtitle = copy.readySubtitle;
      icon = Icons.verified_user_rounded;
    } else {
      title = copy.beforeStartTitle;
      subtitle = copy.beforeStartSubtitle;
      icon = Icons.shield_outlined;
    }

    // A live region, so screen readers announce the change when navigation
    // pauses or everything becomes ready.
    return Semantics(
      liveRegion: true,
      container: true,
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.brown.shade100,
            ),
            child: Icon(icon, size: 34, color: SafetyColors.strong),
          ),
          const SizedBox(height: 12),
          Semantics(
            header: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: SafetyColors.strong,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              height: 1.35,
              color: SafetyColors.body,
            ),
          ),
        ],
      ),
    );
  }
}

class _ChecklistCard extends StatelessWidget {
  const _ChecklistCard({required this.safety, required this.copy});

  final NavigationSafetyState safety;
  final SafetyCopy copy;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (final requirement in SafetyRequirement.values) {
      if (rows.isNotEmpty) {
        rows.add(Divider(height: 1, thickness: 1, color: SafetyColors.outline));
      }
      rows.add(_RequirementRow(
        requirement: requirement,
        status: safety.statusOf(requirement),
        isNext: requirement == safety.firstIssue,
        copy: copy,
      ));
    }
    return Container(
      decoration: BoxDecoration(
        color: SafetyColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: SafetyColors.outline),
      ),
      child: Column(children: rows),
    );
  }
}

class _RequirementRow extends StatelessWidget {
  const _RequirementRow({
    required this.requirement,
    required this.status,
    required this.isNext,
    required this.copy,
  });

  final SafetyRequirement requirement;
  final RequirementStatus status;
  final bool isNext;
  final SafetyCopy copy;

  @override
  Widget build(BuildContext context) {
    final title = copy.title(requirement);
    final description = copy.status(requirement, status);
    final skipped = status == RequirementStatus.skipped;

    return Semantics(
      container: true,
      label: '$title: $description',
      excludeSemantics: true,
      child: Opacity(
        opacity: skipped ? 0.6 : 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isNext ? SafetyColors.strong : AppColors.brown.shade100,
                ),
                child: Icon(
                  copy.icon(requirement),
                  size: 20,
                  color: isNext ? AppColors.cream : SafetyColors.strong,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: SafetyColors.strong,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.3,
                        fontWeight: isNext ? FontWeight.w600 : FontWeight.w400,
                        color: SafetyColors.body,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _StatusMark(status: status),
            ],
          ),
        ),
      ),
    );
  }
}

/// The status as a shape, not only a color: check, alert, spinner or dash.
class _StatusMark extends StatelessWidget {
  const _StatusMark({required this.status});

  final RequirementStatus status;

  @override
  Widget build(BuildContext context) {
    if (status == RequirementStatus.inProgress ||
        status == RequirementStatus.unknown) {
      return SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(
          strokeWidth: 2.5,
          color: SafetyColors.accent,
        ),
      );
    }
    final (icon, color) = switch (status) {
      RequirementStatus.ok => (Icons.check_circle_rounded, SafetyColors.accent),
      RequirementStatus.skipped =>
        (Icons.remove_circle_outline_rounded, SafetyColors.muted),
      _ => (Icons.error_rounded, SafetyColors.strong),
    };
    return Icon(icon, size: 26, color: color);
  }
}

class _PanelButton extends StatelessWidget {
  const _PanelButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    required this.filled,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    const textStyle = TextStyle(fontSize: 16, fontWeight: FontWeight.w800);
    final child = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 22),
        const SizedBox(width: 8),
        Flexible(child: Text(label, textAlign: TextAlign.center)),
      ],
    );

    if (filled) {
      return FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: SafetyColors.strong,
          foregroundColor: AppColors.cream,
          disabledBackgroundColor: AppColors.brown.shade200,
          disabledForegroundColor: AppColors.cream,
          minimumSize: const Size.fromHeight(54),
          shape: shape,
          textStyle: textStyle,
        ),
        child: child,
      );
    }
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: SafetyColors.strong,
        side: BorderSide(color: SafetyColors.strong, width: 1.5),
        minimumSize: const Size.fromHeight(54),
        shape: shape,
        textStyle: textStyle,
      ),
      child: child,
    );
  }
}
