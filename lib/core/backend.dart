import 'package:flutter/services.dart';

import 'models.dart';

/// Everything the UI can ask of the native layer. The native SQLite repository is the single
/// source of truth; Dart keeps no copy of the data beyond the latest [Snapshot].
///
/// Tests implement this interface with an in-memory fake.
abstract class DoseBackend {
  Future<Snapshot> snapshot();
  Future<void> reconcile();

  Future<SchedulePreview> previewSchedule(MedicationDraft draft);
  Future<int> createMedication(MedicationDraft draft);
  Future<void> updateMedication(int id, MedicationDraft draft, {int? planAt});
  Future<void> pause(int id);
  Future<void> archive(int id);

  /// [newPlanAt] null keeps the existing due time; otherwise a new first-dose plan is set.
  Future<void> resume(int id, {int? newPlanAt});
  Future<void> restart(int id, int planAt);
  Future<void> delete(int id);

  Future<LogOutcome> logDose(
    int medicationId, {
    int? takenAt,
    bool confirmEarly = false,
  });
  Future<void> updateDoseTime(int doseId, int takenAt);
  Future<void> deleteDose(int doseId);

  Future<AppSettings> updateSetting(String key, Object value);

  Future<int> createProfile(String name, int color, {String? tone});
  Future<void> updateProfile(int id, String name, int color, {String? tone});

  /// Opens the system alarm-tone picker. Null if cancelled.
  Future<ToneChoice?> pickTone(String? current);

  /// Removes the profile with its medications and dose history.
  Future<void> deleteProfile(int id);

  /// Opens the system "save as" picker. Returns false if the user cancelled.
  Future<bool> exportBackup();

  /// Opens the system file picker and validates the chosen file. Null if cancelled.
  Future<BackupPreview?> importPick();
  Future<void> importConfirm();
  Future<void> importCancel();

  Future<bool> requestNotificationPermission();
  Future<void> openExactAlarmSettings();
  Future<void> openNotificationSettings();
}

/// MethodChannel implementation. The channel carries only primitives and maps.
class NativeBackend implements DoseBackend {
  NativeBackend([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'com.amwolfstein.dose/native';
  final MethodChannel _channel;

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw NativeException(e.code, e.message);
    }
  }

  @override
  Future<Snapshot> snapshot() async {
    final map = await _call<Map<Object?, Object?>>('snapshot');
    return Snapshot.fromMap(map!);
  }

  @override
  Future<void> reconcile() => _call<void>('reconcile');

  @override
  Future<SchedulePreview> previewSchedule(MedicationDraft draft) async {
    final map = await _call<Map<Object?, Object?>>(
      'previewSchedule',
      draft.toArgs(),
    );
    return SchedulePreview(
      nextDueAt: (map?['nextDueAt'] as num?)?.toInt(),
      endAt: (map?['endAt'] as num?)?.toInt(),
    );
  }

  @override
  Future<int> createMedication(MedicationDraft draft) async =>
      (await _call<int>('createMedication', draft.toArgs()))!;

  @override
  Future<void> updateMedication(int id, MedicationDraft draft, {int? planAt}) =>
      _call<void>('updateMedication', {
        'id': id,
        ...draft.toArgs(),
        'planAt': planAt,
      });

  @override
  Future<void> pause(int id) => _call<void>('pause', {'id': id});

  @override
  Future<void> archive(int id) => _call<void>('archive', {'id': id});

  @override
  Future<void> resume(int id, {int? newPlanAt}) => _call<void>('resume', {
    'id': id,
    'plan': newPlanAt == null ? 'retain' : 'newPlan',
    'planAt': ?newPlanAt,
  });

  @override
  Future<void> restart(int id, int planAt) =>
      _call<void>('restart', {'id': id, 'planAt': planAt});

  @override
  Future<void> delete(int id) => _call<void>('delete', {'id': id});

  @override
  Future<LogOutcome> logDose(
    int medicationId, {
    int? takenAt,
    bool confirmEarly = false,
  }) async {
    final map = await _call<Map<Object?, Object?>>('logDose', {
      'medicationId': medicationId,
      'takenAt': takenAt,
      'confirmEarly': confirmEarly,
    });
    final status = switch (map?['status']) {
      'recorded' => LogStatus.recorded,
      'duplicate' => LogStatus.duplicate,
      'stale' => LogStatus.stale,
      _ => LogStatus.needsConfirmation,
    };
    return LogOutcome(
      status,
      doseId: (map?['doseId'] as num?)?.toInt(),
      dueAt: (map?['dueAt'] as num?)?.toInt(),
    );
  }

  @override
  Future<void> updateDoseTime(int doseId, int takenAt) =>
      _call<void>('updateDoseTime', {'doseId': doseId, 'takenAt': takenAt});

  @override
  Future<void> deleteDose(int doseId) =>
      _call<void>('deleteDose', {'doseId': doseId});

  @override
  Future<AppSettings> updateSetting(String key, Object value) async {
    final map = await _call<Map<Object?, Object?>>('updateSetting', {
      'key': key,
      'value': value.toString(),
    });
    return AppSettings.fromMap(map!);
  }

  @override
  Future<int> createProfile(String name, int color, {String? tone}) async =>
      (await _call<int>('createProfile', {
        'name': name,
        'color': color,
        'tone': tone,
      }))!;

  @override
  Future<void> updateProfile(int id, String name, int color, {String? tone}) =>
      _call<void>('updateProfile', {
        'id': id,
        'name': name,
        'color': color,
        'tone': tone,
      });

  @override
  Future<ToneChoice?> pickTone(String? current) async {
    final m = await _call<Map<Object?, Object?>>('pickTone', {
      'current': current,
    });
    if (m == null) return null;
    return ToneChoice(m['value']! as String, m['title'] as String?);
  }

  @override
  Future<void> deleteProfile(int id) =>
      _call<void>('deleteProfile', {'id': id});

  @override
  Future<bool> exportBackup() async {
    final map = await _call<Map<Object?, Object?>>('exportBackup');
    return map?['saved'] == true;
  }

  @override
  Future<BackupPreview?> importPick() async {
    final map = await _call<Map<Object?, Object?>>('importPick');
    if (map == null) return null;
    return BackupPreview(
      exportedAt: (map['exportedAt'] as num).toInt(),
      medicationCount: (map['medicationCount'] as num).toInt(),
      doseCount: (map['doseCount'] as num).toInt(),
    );
  }

  @override
  Future<void> importConfirm() => _call<void>('importConfirm');

  @override
  Future<void> importCancel() => _call<void>('importCancel');

  @override
  Future<bool> requestNotificationPermission() async =>
      (await _call<bool>('requestNotificationPermission')) ?? false;

  @override
  Future<void> openExactAlarmSettings() =>
      _call<void>('openExactAlarmSettings');

  @override
  Future<void> openNotificationSettings() =>
      _call<void>('openNotificationSettings');
}
