/// Something that must be in place before Droobi can guide the user safely.
///
/// Declared in the order the requirements are checked and fixed: later ones
/// depend on earlier ones (the belt needs Bluetooth, and Bluetooth needs its
/// permission), so the first unmet requirement is always the next step.
enum SafetyRequirement {
  locationPermission,
  locationService,
  bluetoothPermission,
  bluetooth,
  belt;

  /// Requirements that only matter while the belt is used for guidance.
  bool get isBeltRelated =>
      this == bluetoothPermission || this == bluetooth || this == belt;
}

/// The state of one [SafetyRequirement].
enum RequirementStatus {
  /// Not checked yet.
  unknown,

  ok,

  /// Missing; Droobi can ask for it or open the matching system setting.
  actionNeeded,

  /// Permanently denied: only the system's app settings can grant it.
  blocked,

  /// Being fixed right now, for example the belt is connecting.
  inProgress,

  /// Not needed: the user chose to navigate without the belt.
  skipped;

  /// True when this requirement no longer stands in the way.
  bool get isSatisfied => this == ok || this == skipped;
}
