import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/validation.dart';
import '../../l10n/s.dart';
import '../../ui/dialogs.dart';
import '../../ui/profiles.dart';

/// Parses digits typed in Latin or Arabic-Indic numerals. Returns null when empty or invalid.
int? parseWholeNumber(String input) {
  final b = StringBuffer();
  for (final unit in input.trim().codeUnits) {
    if (unit >= 0x30 && unit <= 0x39) {
      b.writeCharCode(unit);
    } else if (unit >= 0x0660 && unit <= 0x0669) {
      b.writeCharCode(0x30 + unit - 0x0660);
    } else if (unit >= 0x06F0 && unit <= 0x06F9) {
      b.writeCharCode(0x30 + unit - 0x06F0);
    } else {
      return null;
    }
  }
  final text = b.toString();
  if (text.isEmpty || text.length > 9) return null;
  return int.parse(text);
}

/// Opens the add/edit form as a bottom sheet that covers most of the screen, as iOS does for
/// "New ..." screens. The sheet's own Navigator.pop closes it after saving.
Future<void> showMedicationForm(BuildContext context, {Medication? editing}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    clipBehavior: Clip.antiAlias,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.96,
      child: MedicationFormScreen(editing: editing),
    ),
  );
}

enum IntervalUnit { minutes, hours, days }

const _unitMinutes = {
  IntervalUnit.minutes: 1,
  IntervalUnit.hours: 60,
  IntervalUnit.days: 1440,
};

/// Add or edit a medication. When [editing] is given the form is prefilled; the first-dose
/// section only appears while creating, or when editing a medication that is still waiting
/// for its planned first dose.
class MedicationFormScreen extends ConsumerStatefulWidget {
  const MedicationFormScreen({super.key, this.editing});
  final Medication? editing;

  @override
  ConsumerState<MedicationFormScreen> createState() =>
      _MedicationFormScreenState();
}

class _MedicationFormScreenState extends ConsumerState<MedicationFormScreen> {
  final _name = TextEditingController();
  final _dosage = TextEditingController();
  final _interval = TextEditingController(text: '8');
  final _days = TextEditingController(text: '7');

  IntervalUnit _unit = IntervalUnit.hours;
  bool _limited = false;
  bool _alarm = true;
  FirstDoseKind _kind = FirstDoseKind.taken;
  int? _profileId; // null until chosen; then the editing/filter default applies
  int? _pickedTime; // null until the user chooses a time
  bool _submitted = false;
  bool _saving = false;
  SchedulePreview? _preview;
  int _previewSeq = 0;
  Timer? _previewTimer;

  Medication? get _editing => widget.editing;
  bool get _creating => _editing == null;
  bool get _editsPlan => _editing != null && _editing!.isPlanned;
  bool get _showsFirstDose => _creating || _editsPlan;

  @override
  void initState() {
    super.initState();
    final m = _editing;
    if (m != null) {
      _name.text = m.name;
      _dosage.text = m.dosage ?? '';
      final minutes = m.intervalMinutes;
      if (minutes % 1440 == 0) {
        _unit = IntervalUnit.days;
        _interval.text = '${minutes ~/ 1440}';
      } else if (minutes % 60 == 0) {
        _unit = IntervalUnit.hours;
        _interval.text = '${minutes ~/ 60}';
      } else {
        _unit = IntervalUnit.minutes;
        _interval.text = '$minutes';
      }
      _limited = m.durationDays != null;
      if (m.durationDays != null) _days.text = '${m.durationDays}';
      _alarm = m.remindersOn;
      if (m.isPlanned) _kind = FirstDoseKind.planned;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshPreview());
  }

  @override
  void dispose() {
    _name.dispose();
    _dosage.dispose();
    _interval.dispose();
    _days.dispose();
    _previewTimer?.cancel();
    super.dispose();
  }

  int _now() => ref.read(clockProvider)();

  /// Whose medication this is: the choice made here, else the medication's owner when editing,
  /// else the profile filtered on the Meds tab, else the first profile.
  int get _owner {
    final profiles = ref.read(snapshotProvider).value?.profiles ?? const [];
    final wanted =
        _profileId ?? _editing?.profileId ?? ref.read(medsFilterProvider);
    if (wanted != null && profiles.any((p) => p.id == wanted)) return wanted;
    return profiles.isEmpty ? Profile.defaultId : profiles.first.id;
  }

  int? get _intervalMinutes {
    final n = parseWholeNumber(_interval.text);
    return n == null ? null : n * _unitMinutes[_unit]!;
  }

  int? get _durationDays => _limited ? parseWholeNumber(_days.text) : null;

  /// The first-dose time actually used. Untouched defaults follow the clock at save time.
  int get _firstDoseAt {
    if (_pickedTime != null) return _pickedTime!;
    if (_editsPlan && _kind == FirstDoseKind.planned) {
      return _editing!.planDueAt ?? _now() + 3600000;
    }
    return _kind == FirstDoseKind.taken ? _now() : _now() + 3600000;
  }

  MedicationDraft? _draft() {
    final interval = _intervalMinutes;
    if (interval == null || interval <= 0) return null;
    final dosage = _dosage.text.trim();
    return MedicationDraft(
      name: _name.text.trim(),
      dosage: dosage.isEmpty ? null : dosage,
      intervalMinutes: interval,
      durationDays: _durationDays,
      reminderOn: _alarm,
      profileId: _owner,
      firstDoseKind: _creating ? _kind : null,
      firstDoseAt: _creating ? _firstDoseAt : null,
    );
  }

  Set<DraftError> _errors() {
    final interval = _intervalMinutes ?? 0;
    final errors = DraftValidator.validate(
      name: _name.text,
      dosage: _dosage.text,
      intervalMinutes: interval,
      durationDays: _limited ? (_durationDays ?? 0) : null,
      firstDoseKind: _kind,
      firstDoseAt: _firstDoseAt,
      nowMs: _now(),
      requireFirstDose: _creating,
    );
    if (_editsPlan &&
        _pickedTime != null &&
        _pickedTime! < _now() - DraftLimits.planGraceMs) {
      errors.add(DraftError.plannedInPast);
    }
    return errors;
  }

  Future<void> _refreshPreview() async {
    final draft = _draft();
    final seq = ++_previewSeq;
    if (draft == null || !_creating) {
      if (mounted) setState(() => _preview = null);
      return;
    }
    if (_errors().isNotEmpty) {
      if (mounted) setState(() => _preview = null);
      return;
    }
    try {
      final result = await ref.read(actionsProvider).preview(draft);
      if (mounted && seq == _previewSeq) setState(() => _preview = result);
    } catch (_) {
      if (mounted && seq == _previewSeq) setState(() => _preview = null);
    }
  }

  void _changed(VoidCallback update) {
    setState(update);
    // Typing should not hit the native layer on every key.
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(milliseconds: 250), _refreshPreview);
  }

  Future<void> _pickTime() async {
    final s = S.of(context);
    final now = _now();
    final taken = _kind == FirstDoseKind.taken;
    final picked = await pickDateTime(
      context,
      title: s.t(taken ? 'first_taken' : 'planned_time_title'),
      initialMs: _pickedTime ?? _firstDoseAt,
      maxMs: taken ? now : null,
      minMs: taken ? null : now,
    );
    if (picked != null) _changed(() => _pickedTime = picked);
  }

  Future<void> _save() async {
    setState(() => _submitted = true);
    final draft = _draft();
    if (draft == null || _errors().isNotEmpty) return;
    setState(() => _saving = true);
    try {
      final actions = ref.read(actionsProvider);
      if (_creating) {
        await actions.create(draft);
      } else {
        await actions.update(
          _editing!.id,
          draft,
          planAt: _editsPlan ? _pickedTime : null,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } on NativeException catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        await showError(context, e);
      }
    }
  }

  String? _errorFor(S s, Set<DraftError> all, Set<DraftError> mine) {
    if (!_submitted) return null;
    for (final e in mine) {
      if (all.contains(e)) return s.t(_errorKey(e));
    }
    return null;
  }

  static String _errorKey(DraftError e) => switch (e) {
    DraftError.nameRequired => 'err_name_required',
    DraftError.nameTooLong => 'err_name_long',
    DraftError.dosageTooLong => 'err_dosage_long',
    DraftError.intervalRequired => 'err_interval_required',
    DraftError.intervalTooLong => 'err_interval_long',
    DraftError.durationInvalid => 'err_duration',
    DraftError.firstDoseMissing => 'err_first_missing',
    DraftError.takenInFuture => 'err_taken_future',
    DraftError.plannedInPast => 'err_planned_past',
  };

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fmt = Fmt(s, _now());
    final errors = _errors();

    Widget label(String text) => Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, bottom: 8, top: 20),
      child: Text(text, style: theme.textTheme.titleSmall),
    );

    Widget hint(String text) => Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, top: 8),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
    );

    Widget error(String? text) => text == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ),
          );

    Widget segments<T>({
      required List<(T, String)> options,
      required T selected,
      required ValueChanged<T> onChanged,
    }) => SizedBox(
      width: double.infinity,
      child: SegmentedButton<T>(
        showSelectedIcon: false,
        segments: [
          for (final (value, text) in options)
            ButtonSegment<T>(value: value, label: Text(text)),
        ],
        selected: {selected},
        onSelectionChanged: (set) => onChanged(set.first),
      ),
    );

    final profiles =
        ref.watch(snapshotProvider).value?.profiles ?? const <Profile>[];

    final timeTile = Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        minTileHeight: 64,
        contentPadding: const EdgeInsetsDirectional.only(start: 20, end: 16),
        leading: Icon(Icons.event_rounded, color: scheme.primary),
        title: Text(s.t('first_when')),
        subtitle: Text(
          fmt.dayTime(_firstDoseAt),
          style: theme.textTheme.titleMedium?.copyWith(color: scheme.primary),
        ),
        trailing: const Icon(Icons.edit_calendar_rounded),
        onTap: _pickTime,
      ),
    );

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leadingWidth: 104,
        leading: Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: Text(s.t('cancel')),
          ),
        ),
        centerTitle: true,
        title: Text(s.t(_creating ? 'add_title' : 'edit_title')),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(s.t('save')),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (profiles.length > 1) ...[
            label(s.t('field_profile')),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in profiles)
                  ChoiceChip(
                    label: Text(profileLabel(s, p)),
                    selected: _owner == p.id,
                    onSelected: (_) => setState(() => _profileId = p.id),
                  ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            maxLength: DraftLimits.nameMax + 20,
            decoration: InputDecoration(
              labelText: s.t('field_name'),
              hintText: s.t('field_name_ph'),
              counterText: '',
              errorText: _errorFor(s, errors, {
                DraftError.nameRequired,
                DraftError.nameTooLong,
              }),
            ),
            onChanged: (_) => _changed(() {}),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _dosage,
            maxLength: DraftLimits.dosageMax + 20,
            decoration: InputDecoration(
              labelText: s.t('field_dosage'),
              hintText: s.t('field_dosage_ph'),
              counterText: '',
              errorText: _errorFor(s, errors, {DraftError.dosageTooLong}),
            ),
            onChanged: (_) => _changed(() {}),
          ),
          label(s.t('field_interval')),
          TextField(
            controller: _interval,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                RegExp(r'[0-9\u0660-\u0669\u06F0-\u06F9]'),
              ),
            ],
            maxLength: 6,
            decoration: InputDecoration(
              hintText: '8',
              counterText: '',
              errorText: _errorFor(s, errors, {
                DraftError.intervalRequired,
                DraftError.intervalTooLong,
              }),
            ),
            onChanged: (_) => _changed(() {}),
          ),
          const SizedBox(height: 12),
          segments<IntervalUnit>(
            options: [
              (IntervalUnit.minutes, s.t('unit_minutes')),
              (IntervalUnit.hours, s.t('unit_hours')),
              (IntervalUnit.days, s.t('unit_days')),
            ],
            selected: _unit,
            onChanged: (u) => _changed(() => _unit = u),
          ),
          label(s.t('field_duration')),
          segments<bool>(
            options: [
              (false, s.t('duration_ongoing')),
              (true, s.t('duration_limited')),
            ],
            selected: _limited,
            onChanged: (v) => _changed(() => _limited = v),
          ),
          if (_limited) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _days,
              keyboardType: TextInputType.number,
              maxLength: 4,
              decoration: InputDecoration(
                hintText: '7',
                counterText: '',
                errorText: _errorFor(s, errors, {DraftError.durationInvalid}),
              ),
              onChanged: (_) => _changed(() {}),
            ),
          ],
          label(s.t('field_mode')),
          segments<bool>(
            options: [(true, s.t('mode_alarm')), (false, s.t('mode_schedule'))],
            selected: _alarm,
            onChanged: (v) => _changed(() => _alarm = v),
          ),
          hint(s.t(_alarm ? 'mode_alarm_desc' : 'mode_schedule_desc')),
          if (_showsFirstDose) ...[
            label(s.t('first_dose')),
            if (_creating) ...[
              segments<FirstDoseKind>(
                options: [
                  (FirstDoseKind.taken, s.t('first_taken')),
                  (FirstDoseKind.planned, s.t('first_planned')),
                ],
                selected: _kind,
                onChanged: (k) => _changed(() {
                  _kind = k;
                  _pickedTime = null;
                }),
              ),
              const SizedBox(height: 12),
            ],
            timeTile,
            hint(
              s.t(
                _kind == FirstDoseKind.taken
                    ? 'first_taken_hint'
                    : 'first_planned_hint',
              ),
            ),
            error(
              _errorFor(s, errors, {
                DraftError.firstDoseMissing,
                DraftError.takenInFuture,
                DraftError.plannedInPast,
              }),
            ),
          ],
          if (_creating && _preview != null) ...[
            const SizedBox(height: 20),
            Card(
              color: scheme.tertiaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_preview!.nextDueAt != null)
                      _PreviewLine(
                        icon: Icons.notifications_active_rounded,
                        title: s.t('preview_next'),
                        value: fmt.dayTime(_preview!.nextDueAt!),
                      ),
                    if (_preview!.endAt != null)
                      _PreviewLine(
                        icon: Icons.flag_rounded,
                        title: s.t('preview_ends'),
                        value: fmt.dateTime(_preview!.endAt!),
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Text(
            s.t('notice'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewLine extends StatelessWidget {
  const _PreviewLine({
    required this.icon,
    required this.title,
    required this.value,
  });
  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final on = theme.colorScheme.onTertiaryContainer;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 20, color: on),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.bodyMedium?.copyWith(color: on),
            ),
          ),
          Text(value, style: theme.textTheme.titleSmall?.copyWith(color: on)),
        ],
      ),
    );
  }
}
