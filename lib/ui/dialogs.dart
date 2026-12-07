import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import '../l10n/s.dart';

/// Localized message for any error thrown by the backend.
String errorMessage(S s, Object error) {
  if (error is NativeException) {
    final key = 'err_${error.code}';
    final text = s.t(key);
    return text == key ? s.t('err_generic') : text;
  }
  return s.t('err_generic');
}

Future<void> showError(BuildContext context, Object error) {
  final s = S.of(context);
  return showMessage(context, s.t('error_title'), errorMessage(s, error));
}

Future<void> showMessage(BuildContext context, String title, String body) {
  final s = S.of(context);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('ok'))),
      ],
    ),
  );
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final s = S.of(context);
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      return AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(s.t('cancel')),
          ),
          TextButton(
            style: destructive
                ? TextButton.styleFrom(foregroundColor: scheme.error)
                : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

/// Presents a list of choices in a bottom sheet. Returns the chosen index or null.
Future<int?> chooseOne(
  BuildContext context, {
  required String title,
  String? message,
  required List<String> options,
}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(title, style: theme.textTheme.titleLarge),
              ),
              if (message != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: Text(
                    message,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              for (var i = 0; i < options.length; i++)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  title: Text(options[i]),
                  onTap: () => Navigator.pop(ctx, i),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
}

/// Date picker followed by a time picker. Returns epoch milliseconds, or null if cancelled.
/// [minMs]/[maxMs] bound what can be chosen (for example "not in the future").
Future<int?> pickDateTime(
  BuildContext context, {
  required String title,
  required int initialMs,
  int? minMs,
  int? maxMs,
}) async {
  DateTime dt(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);
  var value = initialMs;
  if (minMs != null && value < minMs) value = minMs;
  if (maxMs != null && value > maxMs) value = maxMs;
  final initial = dt(value);
  final first = minMs == null
      ? DateTime(initial.year - 1)
      : DateUtils.dateOnly(dt(minMs));
  final last = maxMs == null
      ? DateTime(initial.year + 5)
      : DateUtils.dateOnly(dt(maxMs));
  final day = await showDatePicker(
    context: context,
    helpText: title,
    initialDate: DateUtils.dateOnly(initial),
    firstDate: first,
    lastDate: last,
  );
  if (day == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    helpText: title,
    initialTime: TimeOfDay.fromDateTime(initial),
  );
  if (time == null) return null;
  var picked = DateTime(
    day.year,
    day.month,
    day.day,
    time.hour,
    time.minute,
  ).millisecondsSinceEpoch;
  if (minMs != null && picked < minMs) picked = minMs;
  if (maxMs != null && picked > maxMs) picked = maxMs;
  return picked;
}

/// A brief confirmation at the bottom of the screen, announced to screen readers.
void showToast(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
    );
}
