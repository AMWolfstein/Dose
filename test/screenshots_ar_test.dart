import 'package:dose/core/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/screenshot.dart';

/// Run with: DOSE_SCREENSHOTS=1 flutter test test/screenshots_ar_test.dart
void main() {
  final now = DateTime(2026, 3, 10, 12, 0).millisecondsSinceEpoch;

  setUpAll(() async {
    await initializeDateFormatting('ar');
    await loadAppFonts();
  });

  for (final theme in ['light', 'dark']) {
    testWidgets('medications $theme', (tester) async {
      await shoot(
        tester,
        sampleBackend(
          now,
          settings: AppSettings(language: 'ar', theme: theme),
        ),
        name: 'ar_medications_$theme',
        nowMs: now,
      );
    }, skip: !screenshotsEnabled);
  }

  testWidgets('settings', (tester) async {
    await shoot(
      tester,
      sampleBackend(now, settings: const AppSettings(language: 'ar')),
      name: 'ar_settings_light',
      nowMs: now,
      before: (t) async {
        await t.tap(find.text('الإعدادات').last, warnIfMissed: false);
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
      },
    );
  }, skip: !screenshotsEnabled);
}
