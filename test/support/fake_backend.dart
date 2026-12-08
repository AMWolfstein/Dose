import 'package:dose/core/backend.dart';
import 'package:dose/core/updater.dart';
import 'package:dose/core/models.dart';

/// In-memory backend for widget tests. Implements only the rules the tests rely on:
/// next due = latest dose + interval, or the plan before any dose.
class FakeBackend implements DoseBackend {
  FakeBackend({
    List<Medication>? medications,
    List<DoseRecord>? doses,
    List<Profile>? profiles,
    this._settings = const AppSettings(),
    this._permissions = const PermissionStatus(batteryUnrestricted: true),
    this.nowMs = 0,
  }) : profiles = [
         ...(profiles ??
             const [Profile(id: Profile.defaultId, name: '', color: 0)]),
       ],
       medications = [...?medications],
       doses = [...?doses];

  final List<Profile> profiles;
  final List<Medication> medications;
  final List<DoseRecord> doses;
  int nowMs;
  AppSettings _settings;
  final PermissionStatus _permissions;
  int _nextId = 100;
  final List<String> calls = [];

  @override
  Future<Snapshot> snapshot() async => Snapshot(
    nowMs: nowMs,
    medications: List.of(medications),
    doses: List.of(doses),
    settings: _settings,
    permissions: _permissions,
    profiles: List.of(profiles),
  );

  @override
  Future<void> reconcile() async => calls.add('reconcile');

  @override
  Future<SchedulePreview> previewSchedule(MedicationDraft draft) async =>
      SchedulePreview(
        nextDueAt: draft.firstDoseKind == FirstDoseKind.taken
            ? draft.firstDoseAt! + draft.intervalMinutes * 60000
            : draft.firstDoseAt,
        endAt: draft.durationDays == null
            ? null
            : (draft.firstDoseAt ?? nowMs) + draft.durationDays! * 86400000,
      );

  @override
  Future<int> createMedication(MedicationDraft d) async {
    final id = _nextId++;
    final taken = d.firstDoseKind == FirstDoseKind.taken;
    if (taken) {
      doses.add(
        DoseRecord(
          id: _nextId++,
          medicationId: id,
          takenAt: d.firstDoseAt!,
          source: 'APP',
        ),
      );
    }
    medications.add(
      _build(
        id,
        d,
        latest: taken ? d.firstDoseAt : null,
        plan: taken ? null : d.firstDoseAt,
      ),
    );
    calls.add('create');
    return id;
  }

  Medication _build(int id, MedicationDraft d, {int? latest, int? plan}) =>
      Medication(
        id: id,
        name: d.name,
        dosage: d.dosage,
        intervalMinutes: d.intervalMinutes,
        mode: d.reminderOn ? ReminderMode.alarm : ReminderMode.scheduleOnly,
        status: MedStatus.active,
        completed: false,
        planDueAt: plan,
        treatmentStartAt: latest ?? plan ?? nowMs,
        durationDays: d.durationDays,
        endAt: null,
        pausedAt: null,
        snoozeUntil: null,
        latestTakenAt: latest,
        nextDueAt: latest != null ? latest + d.intervalMinutes * 60000 : plan,
        reminderAt: null,
        createdAt: nowMs,
        profileId: d.profileId,
      );

  int _indexOf(int id) => medications.indexWhere((m) => m.id == id);

  Medication _with(Medication m, {MedStatus? status}) => Medication(
    id: m.id,
    name: m.name,
    dosage: m.dosage,
    intervalMinutes: m.intervalMinutes,
    mode: m.mode,
    status: status ?? m.status,
    completed: m.completed,
    planDueAt: m.planDueAt,
    treatmentStartAt: m.treatmentStartAt,
    durationDays: m.durationDays,
    endAt: m.endAt,
    pausedAt: m.pausedAt,
    snoozeUntil: m.snoozeUntil,
    latestTakenAt: m.latestTakenAt,
    nextDueAt: m.nextDueAt,
    reminderAt: m.reminderAt,
    createdAt: m.createdAt,
    profileId: m.profileId,
  );

  @override
  Future<void> updateMedication(
    int id,
    MedicationDraft draft, {
    int? planAt,
  }) async => calls.add('update');

  @override
  Future<void> pause(int id) async {
    medications[_indexOf(id)] = _with(
      medications[_indexOf(id)],
      status: MedStatus.paused,
    );
    calls.add('pause');
  }

  @override
  Future<void> archive(int id) async {
    medications[_indexOf(id)] = _with(
      medications[_indexOf(id)],
      status: MedStatus.archived,
    );
    calls.add('archive');
  }

  @override
  Future<void> resume(int id, {int? newPlanAt}) async {
    medications[_indexOf(id)] = _with(
      medications[_indexOf(id)],
      status: MedStatus.active,
    );
    calls.add('resume');
  }

  @override
  Future<void> restart(int id, int planAt) async => calls.add('restart');

  @override
  Future<void> delete(int id) async {
    medications.removeWhere((m) => m.id == id);
    doses.removeWhere((d) => d.medicationId == id);
    calls.add('delete');
  }

  /// When set, the next [logDose] without `confirmEarly` asks for confirmation.
  bool requireEarlyConfirmation = false;

  @override
  Future<LogOutcome> logDose(
    int medicationId, {
    int? takenAt,
    bool confirmEarly = false,
  }) async {
    final i = _indexOf(medicationId);
    final m = medications[i];
    if (requireEarlyConfirmation && !confirmEarly) {
      return LogOutcome(LogStatus.needsConfirmation, dueAt: m.nextDueAt);
    }
    final at = takenAt ?? nowMs;
    final id = _nextId++;
    doses.add(
      DoseRecord(
        id: id,
        medicationId: medicationId,
        takenAt: at,
        source: 'APP',
      ),
    );
    medications[i] = Medication(
      id: m.id,
      name: m.name,
      dosage: m.dosage,
      intervalMinutes: m.intervalMinutes,
      mode: m.mode,
      status: m.status,
      completed: m.completed,
      planDueAt: m.planDueAt,
      treatmentStartAt: m.treatmentStartAt,
      durationDays: m.durationDays,
      endAt: m.endAt,
      pausedAt: m.pausedAt,
      snoozeUntil: null,
      latestTakenAt: at,
      nextDueAt: at + m.intervalMinutes * 60000,
      reminderAt: m.reminderAt,
      createdAt: m.createdAt,
      profileId: m.profileId,
    );
    calls.add('log:${confirmEarly ? 'confirmed' : 'plain'}');
    return LogOutcome(LogStatus.recorded, doseId: id);
  }

  @override
  Future<void> updateDoseTime(int doseId, int takenAt) async =>
      calls.add('updateDose');

  @override
  Future<void> deleteDose(int doseId) async {
    doses.removeWhere((d) => d.id == doseId);
    calls.add('deleteDose');
  }

  @override
  Future<ToneChoice?> pickTone(String? current) async {
    calls.add('pickTone');
    return nextTone;
  }

  /// What the fake picker returns next (null simulates cancelling).
  ToneChoice? nextTone;

  @override
  Future<int> createProfile(String name, int color, {String? tone}) async {
    final id = _nextId++;
    profiles.add(Profile(id: id, name: name, color: color, tone: tone));
    calls.add('createProfile');
    return id;
  }

  @override
  Future<void> updateProfile(
    int id,
    String name,
    int color, {
    String? tone,
  }) async {
    final i = profiles.indexWhere((p) => p.id == id);
    profiles[i] = Profile(id: id, name: name, color: color, tone: tone);
    calls.add('updateProfile');
  }

  @override
  Future<void> deleteProfile(int id) async {
    final gone = {
      for (final m in medications)
        if (m.profileId == id) m.id,
    };
    medications.removeWhere((m) => gone.contains(m.id));
    doses.removeWhere((d) => gone.contains(d.medicationId));
    profiles.removeWhere((p) => p.id == id);
    calls.add('deleteProfile');
  }

  @override
  Future<AppSettings> updateSetting(String key, Object value) async {
    final s = _settings;
    _settings = AppSettings(
      language: key == SettingKeys.language ? value as String : s.language,
      theme: key == SettingKeys.theme ? value as String : s.theme,
      reminderSound: key == SettingKeys.reminderSound
          ? value as bool
          : s.reminderSound,
      reminderVibration: key == SettingKeys.reminderVibration
          ? value as bool
          : s.reminderVibration,
      snoozeMinutes: key == SettingKeys.snoozeMinutes
          ? value as int
          : s.snoozeMinutes,
      alarmTone: key == SettingKeys.alarmTone ? value as String : s.alarmTone,
    );
    calls.add('setting:$key=$value');
    return _settings;
  }

  @override
  Future<bool> exportBackup() async => true;

  @override
  Future<BackupPreview?> importPick() async => null;

  @override
  Future<void> importConfirm() async {}

  @override
  Future<void> importCancel() async {}

  @override
  Future<bool> requestNotificationPermission() async => true;

  @override
  Future<void> openExactAlarmSettings() async {}

  @override
  Future<void> openNotificationSettings() async {}
}

/// A running medication for tests. Times are epoch milliseconds.
Medication testMed({
  int id = 1,
  String name = 'Amoxicillin',
  String? dosage = '500 mg',
  int intervalMinutes = 480,
  int? latestTakenAt,
  int? nextDueAt,
  int? planDueAt,
  MedStatus status = MedStatus.active,
  bool completed = false,
  int? endAt,
  ReminderMode mode = ReminderMode.alarm,
  int profileId = Profile.defaultId,
}) => Medication(
  id: id,
  name: name,
  dosage: dosage,
  intervalMinutes: intervalMinutes,
  mode: mode,
  status: status,
  completed: completed,
  planDueAt: planDueAt,
  treatmentStartAt: latestTakenAt ?? planDueAt ?? 0,
  durationDays: endAt == null ? null : 7,
  endAt: endAt,
  pausedAt: null,
  snoozeUntil: null,
  latestTakenAt: latestTakenAt,
  nextDueAt:
      nextDueAt ??
      (latestTakenAt == null
          ? planDueAt
          : latestTakenAt + intervalMinutes * 60000),
  reminderAt: null,
  createdAt: 0,
  profileId: profileId,
);

/// Updater fake: no network, configurable latest release.
class FakeUpdateBackend implements UpdateBackend {
  FakeUpdateBackend({
    this.current = '1.0.0',
    this.latest,
    this.autoUpdate = true,
    this.canInstall = true,
    this.metered = false,
    this.failWith,
  });

  final String current;
  UpdateInfo? latest;
  bool autoUpdate;
  bool canInstall;
  bool metered;
  String? failWith;
  int lastCheckAt = 0;
  bool downloaded = false;
  final List<String> calls = [];

  @override
  Future<UpdaterInfo> info() async => UpdaterInfo(
    versionName: current,
    autoUpdate: autoUpdate,
    canInstall: canInstall,
    metered: metered,
    lastCheckAt: lastCheckAt,
    downloaded: downloaded,
  );

  @override
  Future<void> setAutoUpdate(bool value) async => autoUpdate = value;

  @override
  Future<void> openInstallPermission() async => calls.add('permission');

  @override
  Future<UpdateInfo?> fetchLatest() async {
    calls.add('fetch');
    if (failWith != null) throw NativeException(failWith!);
    lastCheckAt = DateTime.now().millisecondsSinceEpoch;
    return latest;
  }

  @override
  Future<void> download(String url) async {
    calls.add('download');
    downloaded = true;
  }

  @override
  Future<void> install() async => calls.add('install');
}
