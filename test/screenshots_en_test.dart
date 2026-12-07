import 'package:dose/core/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'support/screenshot.dart';

/// Run with: DOSE_SCREENSHOTS=1 flutter test test/screenshots_en_test.dart
void main() {
  final now = DateTime(2026, 3, 10, 12, 0).millisecondsSinceEpoch;

  setUpAll(() async {
    await initializeDateFormatting('en');
    await loadAppFonts();
  });

  Future<void> tab(WidgetTester t, String label) async {
    await t.tap(find.text(label).last, warnIfMissed: false);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
  }

  for (final theme in ['light', 'dark']) {
    final settings = AppSettings(theme: theme);

    testWidgets('medications $theme', (tester) async {
      await shoot(
        tester,
        sampleBackend(now, settings: settings),
        name: 'en_medications_$theme',
        nowMs: now,
      );
    }, skip: !screenshotsEnabled);

    testWidgets('settings $theme', (tester) async {
      await shoot(
        tester,
        sampleBackend(now, settings: settings),
        name: 'en_settings_$theme',
        nowMs: now,
        before: (t) => tab(t, 'Settings'),
      );
    }, skip: !screenshotsEnabled);
  }

  testWidgets('history', (tester) async {
    await shoot(
      tester,
      sampleBackend(now, settings: const AppSettings()),
      name: 'en_history_light',
      nowMs: now,
      before: (t) => tab(t, 'History'),
    );
  }, skip: !screenshotsEnabled);

  testWidgets('archive', (tester) async {
    await shoot(
      tester,
      sampleBackend(now, settings: const AppSettings()),
      name: 'en_archive_light',
      nowMs: now,
      before: (t) => tab(t, 'Archive'),
    );
  }, skip: !screenshotsEnabled);

  testWidgets('details', (tester) async {
    await shoot(
      tester,
      sampleBackend(now, settings: const AppSettings()),
      name: 'en_details_light',
      nowMs: now,
      before: (t) async {
        await t.tap(find.text('Amoxicillin').first, warnIfMissed: false);
        await t.pump();
        await t.pump(const Duration(milliseconds: 600));
      },
    );
  }, skip: !screenshotsEnabled);

  testWidgets('add form', (tester) async {
    await shoot(
      tester,
      sampleBackend(now, settings: const AppSettings()),
      name: 'en_add_light',
      nowMs: now,
      before: (t) async {
        await t.tap(find.byType(FloatingActionButton), warnIfMissed: false);
        await t.pump();
        await t.pump(const Duration(milliseconds: 700));
      },
    );
  }, skip: !screenshotsEnabled);
}
