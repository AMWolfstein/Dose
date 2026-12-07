import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../l10n/s.dart';
import '../../ui/dialogs.dart';

String sourceLabel(S s, DoseRecord dose) => switch (dose.source) {
  'NOTIFICATION' => s.t('source_notification'),
  'WIDGET' => s.t('source_widget'),
  _ => s.t('source_app'),
};

/// Change time or delete a recorded dose. Future times are rejected by the date picker bounds
/// and again by the native layer.
Future<void> showDoseMenu(
  BuildContext context,
  WidgetRef ref,
  DoseRecord dose,
) async {
  final s = S.of(context);
  final choice = await chooseOne(
    context,
    title: s.t('edit_dose_title'),
    options: [s.t('edit_dose_time'), s.t('delete_dose')],
  );
  if (choice == null || !context.mounted) return;
  final actions = ref.read(actionsProvider);
  try {
    if (choice == 0) {
      final now = ref.read(clockProvider)();
      final picked = await pickDateTime(
        context,
        title: s.t('edit_dose_title'),
        initialMs: dose.takenAt,
        maxMs: now,
      );
      if (picked != null) await actions.updateDoseTime(dose.id, picked);
    } else {
      final ok = await confirm(
        context,
        title: s.t('delete_dose_title'),
        body: s.t('delete_dose_body'),
        confirmLabel: s.t('delete'),
        destructive: true,
      );
      if (ok) await actions.deleteDose(dose.id);
    }
  } on NativeException catch (e) {
    if (context.mounted) await showError(context, e);
  }
}
