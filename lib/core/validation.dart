import 'models.dart';

/// Reasons a medication draft can't be saved. These mirror the authoritative checks in the
/// native domain (DoseService); the UI uses them for immediate, field-level feedback.
enum DraftError {
  nameRequired,
  nameTooLong,
  dosageTooLong,
  intervalRequired,
  intervalTooLong,
  durationInvalid,
  firstDoseMissing,
  takenInFuture,
  plannedInPast,
}

class DraftLimits {
  static const nameMax = 80;
  static const dosageMax = 60;
  static const intervalMaxMinutes = 30 * 24 * 60;
  static const durationMinDays = 1;
  static const durationMaxDays = 3650;

  /// A planned time this close to "now" is accepted (matches the native grace window).
  static const planGraceMs = 120000;
}

class DraftValidator {
  const DraftValidator._();

  static Set<DraftError> validate({
    required String name,
    String? dosage,
    required int intervalMinutes,
    int? durationDays,
    FirstDoseKind? firstDoseKind,
    int? firstDoseAt,
    required int nowMs,
    bool requireFirstDose = true,
  }) {
    final errors = <DraftError>{};
    final trimmed = name.trim();
    if (trimmed.isEmpty) errors.add(DraftError.nameRequired);
    if (trimmed.length > DraftLimits.nameMax) {
      errors.add(DraftError.nameTooLong);
    }
    if ((dosage?.trim().length ?? 0) > DraftLimits.dosageMax) {
      errors.add(DraftError.dosageTooLong);
    }
    if (intervalMinutes <= 0) errors.add(DraftError.intervalRequired);
    if (intervalMinutes > DraftLimits.intervalMaxMinutes) {
      errors.add(DraftError.intervalTooLong);
    }
    if (durationDays != null &&
        (durationDays < DraftLimits.durationMinDays ||
            durationDays > DraftLimits.durationMaxDays)) {
      errors.add(DraftError.durationInvalid);
    }
    if (requireFirstDose) {
      if (firstDoseKind == null || firstDoseAt == null) {
        errors.add(DraftError.firstDoseMissing);
      } else if (firstDoseKind == FirstDoseKind.taken && firstDoseAt > nowMs) {
        errors.add(DraftError.takenInFuture);
      } else if (firstDoseKind == FirstDoseKind.planned &&
          firstDoseAt < nowMs - DraftLimits.planGraceMs) {
        errors.add(DraftError.plannedInPast);
      }
    }
    return errors;
  }
}
