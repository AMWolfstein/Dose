import 'package:dose/core/models.dart';
import 'package:dose/core/validation.dart';
import 'package:dose/features/medications/medication_form_screen.dart'
    show parseWholeNumber;
import 'package:flutter_test/flutter_test.dart';

Set<DraftError> check({
  String name = 'Ibuprofen',
  String? dosage,
  int interval = 480,
  int? days,
  FirstDoseKind? kind = FirstDoseKind.taken,
  int? at,
  int now = 1000000000,
  bool requireFirst = true,
}) => DraftValidator.validate(
  name: name,
  dosage: dosage,
  intervalMinutes: interval,
  durationDays: days,
  firstDoseKind: kind,
  firstDoseAt: at ?? now - 60000,
  nowMs: now,
  requireFirstDose: requireFirst,
);

void main() {
  group('DraftValidator', () {
    test('accepts a normal draft', () => expect(check(), isEmpty));

    test('requires a name and limits its length', () {
      expect(check(name: '   '), {DraftError.nameRequired});
      expect(check(name: 'x' * 81), {DraftError.nameTooLong});
      expect(check(name: 'x' * 80), isEmpty);
    });

    test('limits dosage length', () {
      expect(check(dosage: 'y' * 61), {DraftError.dosageTooLong});
      expect(check(dosage: 'y' * 60), isEmpty);
    });

    test('interval must be positive and at most 30 days', () {
      expect(check(interval: 0), {DraftError.intervalRequired});
      expect(check(interval: -5), {DraftError.intervalRequired});
      expect(check(interval: 43200), isEmpty);
      expect(check(interval: 43201), {DraftError.intervalTooLong});
    });

    test('duration is optional but bounded', () {
      expect(check(days: null), isEmpty);
      expect(check(days: 0), {DraftError.durationInvalid});
      expect(check(days: 3651), {DraftError.durationInvalid});
      expect(check(days: 3650), isEmpty);
    });

    test('a taken first dose cannot be in the future', () {
      expect(check(kind: FirstDoseKind.taken, at: 1000000001), {
        DraftError.takenInFuture,
      });
      expect(check(kind: FirstDoseKind.taken, at: 1000000000), isEmpty);
    });

    test(
      'a planned first dose cannot be in the past beyond the grace window',
      () {
        expect(check(kind: FirstDoseKind.planned, at: 1000000000 - 120001), {
          DraftError.plannedInPast,
        });
        expect(
          check(kind: FirstDoseKind.planned, at: 1000000000 - 120000),
          isEmpty,
        );
        expect(
          check(kind: FirstDoseKind.planned, at: 1000000000 + 3600000),
          isEmpty,
        );
      },
    );

    test('first dose is only required when creating', () {
      expect(check(kind: null, requireFirst: true), {
        DraftError.firstDoseMissing,
      });
      expect(check(kind: null, requireFirst: false), isEmpty);
    });
  });

  group('parseWholeNumber', () {
    test('reads Latin and Arabic-Indic digits', () {
      expect(parseWholeNumber('8'), 8);
      expect(parseWholeNumber(' 12 '), 12);
      expect(parseWholeNumber('٨'), 8);
      expect(parseWholeNumber('١٢'), 12);
      expect(parseWholeNumber('۱۲'), 12);
    });

    test('rejects empty, decimals, signs and absurd lengths', () {
      expect(parseWholeNumber(''), isNull);
      expect(parseWholeNumber('1.5'), isNull);
      expect(parseWholeNumber('-3'), isNull);
      expect(parseWholeNumber('abc'), isNull);
      expect(parseWholeNumber('1234567890'), isNull);
    });
  });
}
