import 'package:dose/core/format.dart';
import 'package:dose/l10n/s.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('ar');
  });

  const en = S(Locale('en'));
  const ar = S(Locale('ar'));
  final now = DateTime(2026, 3, 10, 12, 0).millisecondsSinceEpoch;

  group('countdown', () {
    test('formats HH:MM:SS', () {
      final f = Fmt(en, now);
      expect(f.countdown(0), '00:00:00');
      expect(f.countdown(3661000), '01:01:01');
      expect(f.countdown(8 * 3600000), '08:00:00');
      expect(f.countdown(100 * 3600000 + 1000), '100:00:01');
    });

    test(
      'uses the absolute value for overdue spans',
      () => expect(Fmt(en, now).countdown(-90000), '00:01:30'),
    );

    test(
      'uses Arabic-Indic digits in Arabic',
      () => expect(Fmt(ar, now).countdown(3661000), '٠١:٠١:٠١'),
    );
  });

  group('duration', () {
    test('minutes, hours and days', () {
      final f = Fmt(en, now);
      expect(f.duration(30), '30 min');
      expect(f.duration(480), '8 h');
      expect(f.duration(90), '1 h 30 min');
      expect(f.duration(1440), '1 d');
      expect(f.duration(1440 + 4 * 60), '1 d 4 h');
    });

    test('every', () {
      expect(Fmt(en, now).every(360), 'Every 6 h');
      expect(Fmt(ar, now).every(360), 'كل ٦ ساعة');
    });
  });

  group('day labels', () {
    final f = Fmt(en, now);
    test('today, tomorrow and yesterday', () {
      expect(
        f.dayLabel(DateTime(2026, 3, 10, 23, 59).millisecondsSinceEpoch),
        'Today',
      );
      expect(
        f.dayLabel(DateTime(2026, 3, 11, 0, 1).millisecondsSinceEpoch),
        'Tomorrow',
      );
      expect(
        f.dayLabel(DateTime(2026, 3, 9, 23, 0).millisecondsSinceEpoch),
        'Yesterday',
      );
    });

    test('other days use a short date', () {
      expect(
        f.dayLabel(DateTime(2026, 3, 20, 8, 0).millisecondsSinceEpoch),
        'Mar 20',
      );
    });
  });

  group('plurals', () {
    test('English', () {
      expect(en.plural('meds', 1), '1 medication');
      expect(en.plural('meds', 0), '0 medications');
      expect(en.plural('meds', 5), '5 medications');
    });

    test('Arabic categories', () {
      expect(ar.plural('meds', 1), 'دواء واحد');
      expect(ar.plural('meds', 2), 'دواءان');
      expect(ar.plural('meds', 3), '3 أدوية');
      expect(ar.plural('meds', 10), '10 أدوية');
      expect(ar.plural('meds', 11), '11 دواءً');
      expect(ar.plural('meds', 99), '99 دواءً');
      expect(ar.plural('meds', 100), '100 دواء');
    });
  });

  test('placeholders are substituted', () {
    expect(en.t('early_body', {'name': 'X', 't': 'noon'}), contains('X'));
    expect(en.t('unknown_key_for_test'), 'unknown_key_for_test');
  });
}
