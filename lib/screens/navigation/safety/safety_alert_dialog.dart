import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../services/safety/safety_requirement.dart';
import 'safety_checklist_panel.dart' show SafetyColors;
import 'safety_copy.dart';

/// Tells the user why navigation was paused and offers the fix.
///
/// Returns true when the user chose the fix (for example "Turn on
/// location"), false for "Not now". The dialog cannot be dismissed by
/// tapping outside it, so the message is not missed.
Future<bool> showSafetyAlertDialog(
  BuildContext context, {
  required SafetyRequirement requirement,
  required RequirementStatus status,
}) async {
  final acted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => SafetyAlertDialog(requirement: requirement, status: status),
  );
  return acted ?? false;
}

class SafetyAlertDialog extends StatelessWidget {
  const SafetyAlertDialog({
    super.key,
    required this.requirement,
    required this.status,
  });

  final SafetyRequirement requirement;
  final RequirementStatus status;

  @override
  Widget build(BuildContext context) {
    final copy = SafetyCopy.of(context);
    final action = copy.action(requirement, status);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );

    return AlertDialog(
      backgroundColor: SafetyColors.background,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: SafetyColors.outline),
      ),
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
      contentPadding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      title: Column(
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.brown.shade100,
            ),
            child: Icon(
              copy.icon(requirement),
              size: 36,
              color: SafetyColors.strong,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            copy.pausedReason(requirement),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: SafetyColors.strong,
            ),
          ),
        ],
      ),
      content: Text(
        copy.pausedMessage(requirement),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 16, height: 1.4, color: SafetyColors.body),
      ),
      actions: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(action != null),
              style: FilledButton.styleFrom(
                backgroundColor: SafetyColors.strong,
                foregroundColor: AppColors.cream,
                minimumSize: const Size.fromHeight(52),
                shape: shape,
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              child: Text(action ?? copy.gotItButton),
            ),
            if (action != null) ...[
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                style: TextButton.styleFrom(
                  foregroundColor: SafetyColors.body,
                  minimumSize: const Size.fromHeight(48),
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: Text(copy.notNowButton),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
