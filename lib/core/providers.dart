import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'backend.dart';
import 'models.dart';

final backendProvider = Provider<DoseBackend>((ref) => NativeBackend());

/// Wall clock in epoch milliseconds. Overridden in tests.
final clockProvider = Provider<int Function()>(
  (ref) =>
      () => DateTime.now().millisecondsSinceEpoch,
);

/// Ticks once per second; used only by small widgets that show a live countdown.
final tickProvider = StreamProvider<int>((ref) {
  final clock = ref.watch(clockProvider);
  return Stream<int>.periodic(const Duration(seconds: 1), (_) => clock());
});

final nowProvider = Provider<int>(
  (ref) => ref.watch(tickProvider).value ?? ref.read(clockProvider)(),
);

/// Holds the latest native snapshot. Every mutation goes through the backend and then
/// replaces the snapshot, so the UI always shows what the native store reports.
class SnapshotNotifier extends AsyncNotifier<Snapshot> {
  DoseBackend get _backend => ref.read(backendProvider);

  @override
  Future<Snapshot> build() => _backend.snapshot();

  /// Reloads from the native store. A failed refresh keeps the previous data.
  Future<void> refresh() async {
    try {
      state = AsyncData(await _backend.snapshot());
    } catch (e, st) {
      if (!state.hasValue) state = AsyncError(e, st);
    }
  }

  /// Re-checks alarms and widgets natively (after resume, time change), then reloads.
  Future<void> reconcileAndRefresh() async {
    try {
      await _backend.reconcile();
    } catch (_) {}
    await refresh();
  }

  void applySettings(AppSettings settings) {
    final current = state.value;
    if (current != null) {
      state = AsyncData(current.copyWith(settings: settings));
    }
  }
}

final snapshotProvider = AsyncNotifierProvider<SnapshotNotifier, Snapshot>(
  SnapshotNotifier.new,
);

final settingsProvider = Provider<AppSettings>(
  (ref) => ref.watch(snapshotProvider).value?.settings ?? const AppSettings(),
);

/// User actions. Each one calls the backend and then reloads the snapshot. Errors are thrown
/// as [NativeException] for the UI to present.
class Actions {
  Actions(this._ref);
  final Ref _ref;

  DoseBackend get _b => _ref.read(backendProvider);
  SnapshotNotifier get _n => _ref.read(snapshotProvider.notifier);

  Future<T> _then<T>(Future<T> call) async {
    try {
      return await call;
    } finally {
      await _n.refresh();
    }
  }

  Future<SchedulePreview> preview(MedicationDraft d) => _b.previewSchedule(d);
  Future<int> create(MedicationDraft d) => _then(_b.createMedication(d));
  Future<void> update(int id, MedicationDraft d, {int? planAt}) =>
      _then(_b.updateMedication(id, d, planAt: planAt));
  Future<void> pause(int id) => _then(_b.pause(id));
  Future<void> archive(int id) => _then(_b.archive(id));
  Future<void> resume(int id, {int? newPlanAt}) =>
      _then(_b.resume(id, newPlanAt: newPlanAt));
  Future<void> restart(int id, int planAt) => _then(_b.restart(id, planAt));
  Future<void> delete(int id) => _then(_b.delete(id));
  Future<LogOutcome> logDose(
    int id, {
    int? takenAt,
    bool confirmEarly = false,
  }) => _then(_b.logDose(id, takenAt: takenAt, confirmEarly: confirmEarly));
  Future<void> updateDoseTime(int doseId, int takenAt) =>
      _then(_b.updateDoseTime(doseId, takenAt));
  Future<void> deleteDose(int doseId) => _then(_b.deleteDose(doseId));

  Future<void> setSetting(String key, Object value) async {
    final settings = await _b.updateSetting(key, value);
    _n.applySettings(settings);
    await _n.refresh();
  }

  Future<int> createProfile(String name, int color, {String? tone}) =>
      _then(_b.createProfile(name, color, tone: tone));
  Future<void> updateProfile(int id, String name, int color, {String? tone}) =>
      _then(_b.updateProfile(id, name, color, tone: tone));
  Future<ToneChoice?> pickTone(String? current) => _b.pickTone(current);
  Future<void> deleteProfile(int id) => _then(_b.deleteProfile(id));

  Future<bool> export() => _b.exportBackup();
  Future<BackupPreview?> importPick() => _b.importPick();
  Future<void> importConfirm() => _then(_b.importConfirm());
  Future<void> importCancel() => _b.importCancel();

  Future<void> requestNotifications() =>
      _then(_b.requestNotificationPermission());
  Future<void> openExactAlarmSettings() => _b.openExactAlarmSettings();
  Future<void> openNotificationSettings() => _b.openNotificationSettings();
}

final actionsProvider = Provider<Actions>(Actions.new);

/// Which person's data History and Archive show. Null means "the first profile".
class SelectedProfile extends Notifier<int?> {
  @override
  int? build() => null;

  void select(int id) => state = id;
}

final selectedProfileProvider = NotifierProvider<SelectedProfile, int?>(
  SelectedProfile.new,
);

/// The profile History and Archive show: the chosen one if it still exists, else the first.
final viewProfileProvider = Provider<int>((ref) {
  final profiles =
      ref.watch(snapshotProvider).value?.profiles ?? const <Profile>[];
  final chosen = ref.watch(selectedProfileProvider);
  if (chosen != null && profiles.any((p) => p.id == chosen)) return chosen;
  return profiles.isEmpty ? Profile.defaultId : profiles.first.id;
});

/// Optional filter on the Meds tab. Null shows everyone.
class MedsFilter extends Notifier<int?> {
  @override
  int? build() => null;

  void select(int? id) => state = id;
}

final medsFilterProvider = NotifierProvider<MedsFilter, int?>(MedsFilter.new);
