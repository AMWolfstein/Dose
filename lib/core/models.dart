import 'package:flutter/foundation.dart';

/// Values mirror the native domain (android/.../domain/Model.kt). All timestamps are epoch
/// milliseconds (UTC); they are converted to local time only when rendered.

enum MedStatus { active, paused, archived }

enum ReminderMode { alarm, scheduleOnly }

/// What the user sees. "Completed" is derived natively from the treatment end time.
enum DisplayStatus { active, paused, archived, completed }

int? _int(Object? v) => (v as num?)?.toInt();

/// A person whose medications are tracked on this device. The default profile has an empty
/// [name], which the UI shows as the localized "Me".
@immutable
class Profile {
  const Profile({
    required this.id,
    required this.name,
    required this.color,
    this.tone,
    this.toneTitle,
  });

  factory Profile.fromMap(Map<Object?, Object?> m) => Profile(
    id: _int(m['id'])!,
    name: m['name'] as String? ?? '',
    color: _int(m['color']) ?? 0,
    tone: m['tone'] as String?,
    toneTitle: m['toneTitle'] as String?,
  );

  static const defaultId = 1;
  static const colorCount = 8;

  final int id;
  final String name;
  final int color;

  /// Alarm tone for this person: a content:// URI, 'silent', or null to follow the app-wide tone.
  final String? tone;

  /// Display name of a custom [tone], when it can be read.
  final String? toneTitle;

  @override
  bool operator ==(Object other) =>
      other is Profile &&
      other.id == id &&
      other.name == name &&
      other.color == color &&
      other.tone == tone &&
      other.toneTitle == toneTitle;

  @override
  int get hashCode => Object.hash(id, name, color, tone, toneTitle);
}

@immutable
class Medication {
  const Medication({
    required this.id,
    required this.name,
    required this.dosage,
    required this.intervalMinutes,
    required this.mode,
    required this.status,
    required this.completed,
    required this.planDueAt,
    required this.treatmentStartAt,
    required this.durationDays,
    required this.endAt,
    required this.pausedAt,
    required this.snoozeUntil,
    required this.latestTakenAt,
    required this.nextDueAt,
    required this.reminderAt,
    required this.createdAt,
    this.profileId = Profile.defaultId,
  });

  factory Medication.fromMap(Map<Object?, Object?> m) => Medication(
    id: _int(m['id'])!,
    name: m['name'] as String,
    dosage: m['dosage'] as String?,
    intervalMinutes: _int(m['intervalMinutes'])!,
    mode: m['mode'] == 'SCHEDULE_ONLY'
        ? ReminderMode.scheduleOnly
        : ReminderMode.alarm,
    status: switch (m['status']) {
      'PAUSED' => MedStatus.paused,
      'ARCHIVED' => MedStatus.archived,
      _ => MedStatus.active,
    },
    completed: m['completed'] == true,
    planDueAt: _int(m['planDueAt']),
    treatmentStartAt: _int(m['treatmentStartAt'])!,
    durationDays: _int(m['durationDays']),
    endAt: _int(m['endAt']),
    pausedAt: _int(m['pausedAt']),
    snoozeUntil: _int(m['snoozeUntil']),
    latestTakenAt: _int(m['latestTakenAt']),
    nextDueAt: _int(m['nextDueAt']),
    reminderAt: _int(m['reminderAt']),
    createdAt: _int(m['createdAt'])!,
    profileId: _int(m['profileId']) ?? Profile.defaultId,
  );

  final int id;
  final String name;
  final String? dosage;
  final int intervalMinutes;
  final ReminderMode mode;
  final MedStatus status;
  final bool completed;
  final int? planDueAt;
  final int treatmentStartAt;
  final int? durationDays;
  final int? endAt;
  final int? pausedAt;
  final int? snoozeUntil;
  final int? latestTakenAt;
  final int? nextDueAt;
  final int? reminderAt;
  final int createdAt;
  final int profileId;

  bool get remindersOn => mode == ReminderMode.alarm;

  /// Appears on My Medications: running and not finished.
  bool get isRunning => status == MedStatus.active && !completed;

  DisplayStatus get display {
    if (completed) return DisplayStatus.completed;
    return switch (status) {
      MedStatus.active => DisplayStatus.active,
      MedStatus.paused => DisplayStatus.paused,
      MedStatus.archived => DisplayStatus.archived,
    };
  }

  /// True when the next dose comes from a plan rather than an actual dose.
  bool get isPlanned => latestTakenAt == null && planDueAt != null;
}

@immutable
class DoseRecord {
  const DoseRecord({
    required this.id,
    required this.medicationId,
    required this.takenAt,
    required this.source,
  });

  factory DoseRecord.fromMap(Map<Object?, Object?> m) => DoseRecord(
    id: _int(m['id'])!,
    medicationId: _int(m['medicationId'])!,
    takenAt: _int(m['takenAt'])!,
    source: m['source'] as String? ?? 'APP',
  );

  final int id;
  final int medicationId;
  final int takenAt;

  /// APP, NOTIFICATION or WIDGET.
  final String source;
}

class SettingKeys {
  static const language = 'language';
  static const theme = 'theme';
  static const reminderSound = 'reminder_sound';
  static const reminderVibration = 'reminder_vibration';
  static const snoozeMinutes = 'snooze_minutes';
  static const alarmTone = 'alarm_tone';
}

/// A tone chosen in the system picker. [value] is 'default', 'silent' or a content:// URI.
@immutable
class ToneChoice {
  const ToneChoice(this.value, [this.title]);
  final String value;
  final String? title;
}

@immutable
class AppSettings {
  const AppSettings({
    this.language = 'system',
    this.theme = 'system',
    this.reminderSound = true,
    this.reminderVibration = true,
    this.snoozeMinutes = 10,
    this.alarmTone = 'default',
    this.alarmToneTitle,
  });

  factory AppSettings.fromMap(Map<Object?, Object?> m) => AppSettings(
    language: m['language'] as String? ?? 'system',
    theme: m['theme'] as String? ?? 'system',
    reminderSound: m['reminderSound'] as bool? ?? true,
    reminderVibration: m['reminderVibration'] as bool? ?? true,
    snoozeMinutes: _int(m['snoozeMinutes']) ?? 10,
    alarmTone: m['alarmTone'] as String? ?? 'default',
    alarmToneTitle: m['alarmToneTitle'] as String?,
  );

  final String language;
  final String theme;
  final bool reminderSound;
  final bool reminderVibration;
  final int snoozeMinutes;
  final String alarmTone;
  final String? alarmToneTitle;
}

@immutable
class PermissionStatus {
  const PermissionStatus({
    this.notificationsEnabled = true,
    this.notificationPermission = true,
    this.exactAlarms = true,
    this.batteryUnrestricted = false,
    this.apiLevel = 34,
  });

  factory PermissionStatus.fromMap(Map<Object?, Object?> m) => PermissionStatus(
    notificationsEnabled: m['notificationsEnabled'] as bool? ?? true,
    notificationPermission: m['notificationPermission'] as bool? ?? true,
    exactAlarms: m['exactAlarms'] as bool? ?? true,
    batteryUnrestricted: m['batteryUnrestricted'] as bool? ?? false,
    apiLevel: _int(m['apiLevel']) ?? 34,
  );

  final bool notificationsEnabled;
  final bool notificationPermission;
  final bool exactAlarms;
  final bool batteryUnrestricted;
  final int apiLevel;

  bool get notificationsOk => notificationsEnabled && notificationPermission;

  /// Reminders are delivered exactly and visibly.
  bool get fullyReliable => notificationsOk && exactAlarms;
}

@immutable
class Snapshot {
  const Snapshot({
    required this.nowMs,
    required this.medications,
    required this.doses,
    required this.settings,
    required this.permissions,
    this.profiles = const [Profile(id: Profile.defaultId, name: '', color: 0)],
  });

  factory Snapshot.fromMap(Map<Object?, Object?> m) => Snapshot(
    nowMs: _int(m['now'])!,
    medications: [
      for (final e in (m['medications'] as List<Object?>? ?? const []))
        Medication.fromMap(e! as Map<Object?, Object?>),
    ],
    doses: [
      for (final e in (m['doses'] as List<Object?>? ?? const []))
        DoseRecord.fromMap(e! as Map<Object?, Object?>),
    ],
    settings: AppSettings.fromMap(
      (m['settings'] as Map<Object?, Object?>?) ?? const {},
    ),
    permissions: PermissionStatus.fromMap(
      (m['permissions'] as Map<Object?, Object?>?) ?? const {},
    ),
    profiles: [
      for (final e in (m['profiles'] as List<Object?>? ?? const []))
        Profile.fromMap(e! as Map<Object?, Object?>),
      if (m['profiles'] == null)
        const Profile(id: Profile.defaultId, name: '', color: 0),
    ],
  );

  final int nowMs;
  final List<Medication> medications;
  final List<DoseRecord> doses;
  final AppSettings settings;
  final PermissionStatus permissions;
  final List<Profile> profiles;

  Snapshot copyWith({AppSettings? settings, PermissionStatus? permissions}) =>
      Snapshot(
        nowMs: nowMs,
        medications: medications,
        doses: doses,
        settings: settings ?? this.settings,
        permissions: permissions ?? this.permissions,
        profiles: profiles,
      );

  /// True when there is more than one person, so owner names are worth showing.
  bool get hasSeveralProfiles => profiles.length > 1;

  Profile? profile(int id) {
    for (final p in profiles) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Medications and doses of one profile; everything when [profileId] is null.
  Snapshot forProfile(int? profileId) {
    if (profileId == null) return this;
    final meds = [
      for (final m in medications)
        if (m.profileId == profileId) m,
    ];
    final ids = {for (final m in meds) m.id};
    return Snapshot(
      nowMs: nowMs,
      medications: meds,
      doses: [
        for (final d in doses)
          if (ids.contains(d.medicationId)) d,
      ],
      settings: settings,
      permissions: permissions,
      profiles: profiles,
    );
  }

  Medication? medication(int id) {
    for (final m in medications) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// Newest first.
  List<DoseRecord> dosesFor(int medicationId) => [
    for (final d in doses)
      if (d.medicationId == medicationId) d,
  ]..sort((a, b) => b.takenAt.compareTo(a.takenAt));

  /// Running medications ordered by due time. Overdue ones come first because they are earliest.
  List<Medication> get running {
    final list = [
      for (final m in medications)
        if (m.isRunning && m.nextDueAt != null) m,
    ];
    list.sort((a, b) {
      final c = a.nextDueAt!.compareTo(b.nextDueAt!);
      return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  /// Paused, archived and completed medications.
  List<Medication> get inactive => [
    for (final m in medications)
      if (!m.isRunning) m,
  ];
}

enum FirstDoseKind { taken, planned }

/// Data entered in the add/edit form.
@immutable
class MedicationDraft {
  const MedicationDraft({
    required this.name,
    required this.dosage,
    required this.intervalMinutes,
    required this.durationDays,
    required this.reminderOn,
    this.profileId = Profile.defaultId,
    this.firstDoseKind,
    this.firstDoseAt,
  });

  final String name;
  final String? dosage;
  final int intervalMinutes;
  final int? durationDays;
  final bool reminderOn;
  final int profileId;
  final FirstDoseKind? firstDoseKind;
  final int? firstDoseAt;

  Map<String, Object?> toArgs() => {
    'name': name,
    'dosage': dosage,
    'intervalMinutes': intervalMinutes,
    'durationDays': durationDays,
    'reminderOn': reminderOn,
    'profileId': profileId,
    if (firstDoseKind != null && firstDoseAt != null) ...{
      'firstDoseKind': firstDoseKind == FirstDoseKind.taken
          ? 'taken'
          : 'planned',
      'firstDoseAt': firstDoseAt,
    },
  };
}

@immutable
class SchedulePreview {
  const SchedulePreview({this.nextDueAt, this.endAt});
  final int? nextDueAt;
  final int? endAt;
}

enum LogStatus { recorded, duplicate, stale, needsConfirmation }

@immutable
class LogOutcome {
  const LogOutcome(this.status, {this.doseId, this.dueAt});
  final LogStatus status;
  final int? doseId;
  final int? dueAt;
}

@immutable
class BackupPreview {
  const BackupPreview({
    required this.exportedAt,
    required this.medicationCount,
    required this.doseCount,
  });
  final int exportedAt;
  final int medicationCount;
  final int doseCount;
}

/// An error returned by the native layer. [code] is a stable identifier such as
/// INVALID_NAME or BACKUP_WRONG_FORMAT; the UI maps it to a localized message.
class NativeException implements Exception {
  const NativeException(this.code, [this.detail]);
  final String code;
  final String? detail;

  @override
  String toString() => 'NativeException($code)';
}
