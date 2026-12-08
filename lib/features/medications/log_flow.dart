import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../l10n/s.dart';
import '../../ui/dialogs.dart';

/// Records a dose taken now, asking for confirmation when it is unusually early and
/// reporting duplicates and stale schedules instead of failing silently.
Future<void> logDoseFlow(
  BuildContext context,
  WidgetRef ref,
  Medication med, {
  int? takenAt,
}) async {
  final s = S.of(context);
  final actions = ref.read(actionsProvider);
  try {
    var outcome = await actions.logDose(med.id, takenAt: takenAt);
    if (outcome.status == LogStatus.needsConfirmation) {
      if (!context.mounted) return;
      final due = outcome.dueAt ?? med.nextDueAt;
      final fmt = Fmt(s, ref.read(clockProvider)());
      final ok = await confirm(
        context,
        title: s.t('early_title'),
        body: s.t('early_body', {
          'name': med.name,
          't': due == null ? '' : fmt.dayTime(due),
        }),
        confirmLabel: s.t('record_anyway'),
      );
      if (!ok || !context.mounted) return;
      outcome = await actions.logDose(
        med.id,
        takenAt: takenAt,
        confirmEarly: true,
      );
    }
    if (!context.mounted) return;
    switch (outcome.status) {
      case LogStatus.recorded:
        HapticFeedback.lightImpact();
        showToast(context, s.t('dose_recorded'));
      case LogStatus.duplicate:
        showToast(context, s.t('dose_duplicate'));
      case LogStatus.stale:
        showToast(context, s.t('dose_stale'));
      case LogStatus.needsConfirmation:
        break;
    }
  } on NativeException catch (e) {
    if (context.mounted) await showError(context, e);
  }
}
