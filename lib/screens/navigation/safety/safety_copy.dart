import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../../services/safety/safety_requirement.dart';

/// All navigation-safety wording in English and Arabic, shared by the
/// checklist, the pause dialog and the spoken alerts so they never drift
/// apart.
class SafetyCopy {
  SafetyCopy.of(this._context);

  final BuildContext _context;

  String _tr(String en, String ar) => _context.tr(en, ar);

  IconData icon(SafetyRequirement requirement) => switch (requirement) {
        SafetyRequirement.locationPermission =>
          Icons.share_location_rounded,
        SafetyRequirement.locationService => Icons.location_on_rounded,
        SafetyRequirement.bluetoothPermission => Icons.bluetooth_searching,
        SafetyRequirement.bluetooth => Icons.bluetooth_rounded,
        SafetyRequirement.belt => Icons.vibration_rounded,
      };

  String title(SafetyRequirement requirement) => switch (requirement) {
        SafetyRequirement.locationPermission =>
          _tr('Location permission', 'إذن الموقع'),
        SafetyRequirement.locationService =>
          _tr('Location (GPS)', 'الموقع (GPS)'),
        SafetyRequirement.bluetoothPermission =>
          _tr('Bluetooth permission', 'إذن البلوتوث'),
        SafetyRequirement.bluetooth => _tr('Bluetooth', 'البلوتوث'),
        SafetyRequirement.belt => _tr('Navigation belt', 'حزام الإرشاد'),
      };

  /// One line describing [status] for [requirement].
  String status(SafetyRequirement requirement, RequirementStatus status) {
    switch (status) {
      case RequirementStatus.unknown:
        return _tr('Checking…', 'جارٍ الفحص…');
      case RequirementStatus.skipped:
        return _tr('Not used on this trip', 'غير مستخدم في هذه الرحلة');
      case RequirementStatus.ok:
        return switch (requirement) {
          SafetyRequirement.locationPermission ||
          SafetyRequirement.bluetoothPermission =>
            _tr('Allowed', 'مسموح'),
          SafetyRequirement.locationService ||
          SafetyRequirement.bluetooth =>
            _tr('On', 'مُفعّل'),
          SafetyRequirement.belt => _tr('Connected', 'متصل'),
        };
      case RequirementStatus.inProgress:
        return requirement == SafetyRequirement.belt
            ? _tr('Connecting…', 'جارٍ الاتصال…')
            : _tr('Turning on…', 'جارٍ التشغيل…');
      case RequirementStatus.blocked:
        return requirement == SafetyRequirement.bluetoothPermission
            ? _tr('Blocked. Allow Nearby devices in the app settings.',
                'مرفوض. اسمح بالأجهزة القريبة من إعدادات التطبيق.')
            : _tr('Blocked. Allow location in the app settings.',
                'مرفوض. اسمح بالموقع من إعدادات التطبيق.');
      case RequirementStatus.actionNeeded:
        return switch (requirement) {
          SafetyRequirement.locationPermission => _tr(
              'Droobi needs your location to guide you.',
              'يحتاج دروبي إلى موقعك لإرشادك.'),
          SafetyRequirement.locationService =>
            _tr('Location is turned off.', 'الموقع متوقف.'),
          SafetyRequirement.bluetoothPermission => _tr(
              'Needed to connect to the belt.', 'مطلوب للاتصال بالحزام.'),
          SafetyRequirement.bluetooth =>
            _tr('Bluetooth is turned off.', 'البلوتوث متوقف.'),
          SafetyRequirement.belt => _tr(
              'Not connected. Switch the belt on and keep it nearby.',
              'غير متصل. شغّل الحزام وأبقه قريبًا منك.'),
        };
    }
  }

  /// Label of the button that fixes [requirement]; null when there is
  /// nothing the user can do but wait.
  String? action(SafetyRequirement requirement, RequirementStatus status) {
    if (status.isSatisfied || status == RequirementStatus.unknown) return null;
    if (status == RequirementStatus.blocked) {
      return _tr('Open app settings', 'فتح إعدادات التطبيق');
    }
    if (status == RequirementStatus.inProgress) return null;
    return switch (requirement) {
      SafetyRequirement.locationPermission =>
        _tr('Allow location', 'السماح بالموقع'),
      SafetyRequirement.locationService =>
        _tr('Turn on location', 'تشغيل الموقع'),
      SafetyRequirement.bluetoothPermission =>
        _tr('Allow Bluetooth', 'السماح بالبلوتوث'),
      SafetyRequirement.bluetooth => _tr('Turn on Bluetooth', 'تشغيل البلوتوث'),
      SafetyRequirement.belt => _tr('Connect belt', 'توصيل الحزام'),
    };
  }

  // Panel ---------------------------------------------------------------------

  String get checkingTitle =>
      _tr('Checking your phone and belt…', 'جارٍ فحص الهاتف والحزام…');

  String get beforeStartTitle => _tr('Before you start', 'قبل أن تبدأ');

  String get beforeStartSubtitle => _tr(
      'Droobi checks that it can guide you safely.',
      'يتأكد دروبي من قدرته على إرشادك بأمان.');

  String get readyTitle => _tr('Ready to go', 'جاهز للانطلاق');

  String get readySubtitle =>
      _tr('Everything is ready.', 'كل شيء جاهز.');

  String get pausedTitle =>
      _tr('Navigation paused', 'الملاحة متوقفة مؤقتًا');

  String get startButton => _tr('Start navigation', 'ابدأ الملاحة');

  String get resumeButton => _tr('Resume navigation', 'استئناف الملاحة');

  String get checkAgainButton => _tr('Check again', 'إعادة الفحص');

  String get skipBeltButton =>
      _tr('Continue without the belt', 'المتابعة بدون الحزام');

  String get skipBeltHint => _tr(
      'Guidance will be on screen only, without vibration.',
      'ستكون الإرشادات على الشاشة فقط، بدون اهتزاز.');

  String get statusPill => _tr('Safety check', 'فحص الأمان');

  String get pausedPill => _tr('Paused', 'متوقفة مؤقتًا');

  // Pause dialog and spoken alerts ---------------------------------------------

  String pausedReason(SafetyRequirement requirement) => switch (requirement) {
        SafetyRequirement.locationPermission => _tr(
            'Location permission was removed',
            'تم سحب إذن الموقع'),
        SafetyRequirement.locationService =>
          _tr('Location was turned off', 'تم إيقاف الموقع'),
        SafetyRequirement.bluetoothPermission => _tr(
            'Bluetooth permission was removed',
            'تم سحب إذن البلوتوث'),
        SafetyRequirement.bluetooth =>
          _tr('Bluetooth was turned off', 'تم إيقاف البلوتوث'),
        SafetyRequirement.belt =>
          _tr('The belt disconnected', 'انقطع اتصال الحزام'),
      };

  String pausedMessage(SafetyRequirement requirement) {
    final stop = _tr('Navigation is paused. Stop walking until it is fixed.',
        'تم إيقاف الملاحة مؤقتًا. توقف عن المشي حتى يتم الإصلاح.');
    final why = switch (requirement) {
      SafetyRequirement.locationPermission ||
      SafetyRequirement.locationService =>
        _tr('Droobi cannot follow your route without your location.',
            'لا يستطيع دروبي متابعة مسارك بدون موقعك.'),
      SafetyRequirement.bluetoothPermission ||
      SafetyRequirement.bluetooth =>
        _tr('The belt cannot guide you without Bluetooth.',
            'لا يستطيع الحزام إرشادك بدون البلوتوث.'),
      SafetyRequirement.belt => _tr(
          'You will not feel directions on the belt. Droobi is trying to reconnect.',
          'لن تشعر بالاتجاهات على الحزام. يحاول دروبي إعادة الاتصال.'),
    };
    return '$why $stop';
  }

  String get notNowButton => _tr('Not now', 'ليس الآن');

  String pausedAnnouncement(SafetyRequirement requirement) =>
      '${pausedReason(requirement)}. ${pausedMessage(requirement)}';

  String get readyAgainAnnouncement => _tr(
      'Everything is ready again. Tap Resume navigation.',
      'كل شيء جاهز مرة أخرى. اضغط «استئناف الملاحة».');

  String beforeStartAnnouncement(
    SafetyRequirement requirement,
    RequirementStatus requirementStatus,
  ) =>
      '$beforeStartTitle: ${title(requirement)}. '
      '${status(requirement, requirementStatus)}';

  String get gotItButton => _tr('OK', 'حسنًا');

  String get gpsSignalLostAnnouncement => _tr(
      'GPS signal lost. Stop and wait in an open area until guidance returns.',
      'فُقدت إشارة GPS. توقف وانتظر في مكان مفتوح حتى تعود الإرشادات.');
}
