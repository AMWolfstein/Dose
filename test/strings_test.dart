import 'dart:io';

import 'package:dose/l10n/strings_ar.dart';
import 'package:dose/l10n/strings_en.dart';
import 'package:flutter_test/flutter_test.dart';

Set<String> _placeholders(String text) =>
    RegExp(r'\{(\w+)\}').allMatches(text).map((m) => m.group(1)!).toSet();

void main() {
  test('Arabic has every English key and no stray non-plural keys', () {
    final missing = stringsEn.keys
        .where((k) => !stringsAr.containsKey(k))
        .toList();
    expect(missing, isEmpty, reason: 'Missing Arabic strings: $missing');
    final plural = RegExp(r'_(zero|one|two|few|many|other)$');
    final stray = stringsAr.keys
        .where((k) => !stringsEn.containsKey(k) && !plural.hasMatch(k))
        .toList();
    expect(stray, isEmpty, reason: 'Arabic-only keys: $stray');
  });

  test('placeholders match between languages', () {
    for (final entry in stringsEn.entries) {
      final ar = stringsAr[entry.key];
      if (ar == null) continue;
      final enHolders = _placeholders(entry.value);
      final arHolders = _placeholders(ar);
      // Arabic singular/dual forms may omit {n} ("one day", "two days").
      expect(arHolders.difference(enHolders), isEmpty, reason: entry.key);
      if (!RegExp(r'_(one|two)$').hasMatch(entry.key)) {
        expect(enHolders.difference(arHolders), isEmpty, reason: entry.key);
      }
    }
  });

  test('every key used in the source exists in both languages', () {
    final used = <String>{};
    final call = RegExp(r"""\.t\(\s*'([a-z_A-Z]+)'""");
    final pluralCall = RegExp(r"""\.plural\(\s*'([a-z_]+)'""");
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart') || file.path.contains('l10n/strings_')) {
        continue;
      }
      final text = file.readAsStringSync();
      used.addAll(call.allMatches(text).map((m) => m.group(1)!));
      for (final m in pluralCall.allMatches(text)) {
        used.add('${m.group(1)}_other');
      }
      // Keys passed through ternaries such as s.t(cond ? 'a' : 'b') or error maps.
      used.addAll(
        RegExp(
          r"""'((?:err|mode|status|first|treatment|perm|theme|language|glass)_[a-z_A-Z]+)'""",
        ).allMatches(text).map((m) => m.group(1)!).where(stringsEn.containsKey),
      );
    }
    expect(used, isNotEmpty);
    final missingEn = used.where((k) => !stringsEn.containsKey(k)).toList();
    final missingAr = used.where((k) => !stringsAr.containsKey(k)).toList();
    expect(
      missingEn,
      isEmpty,
      reason: 'Used but missing in English: $missingEn',
    );
    expect(
      missingAr,
      isEmpty,
      reason: 'Used but missing in Arabic: $missingAr',
    );
  });

  test('every native error code has a localized message', () {
    const codes = [
      'NOT_FOUND',
      'INVALID_NAME',
      'INVALID_DOSAGE',
      'INVALID_INTERVAL',
      'INVALID_DURATION',
      'FUTURE_DOSE_TIME',
      'PLAN_IN_PAST',
      'INVALID_STATE',
      'INVALID_SETTING',
      'INVALID_TIMESTAMP',
      'STALE',
      'BUSY',
      'INTERNAL',
      'EXPORT_FAILED',
      'BACKUP_UNREADABLE',
      'BACKUP_NOT_JSON',
      'BACKUP_WRONG_FORMAT',
      'BACKUP_UNSUPPORTED_VERSION',
      'BACKUP_INVALID_FIELD',
      'BACKUP_MISSING_FIELD',
      'BACKUP_UNKNOWN_REFERENCE',
      'BACKUP_DUPLICATE_ID',
      'BACKUP_TOO_LARGE',
    ];
    for (final c in codes) {
      expect(stringsEn.containsKey('err_$c'), isTrue, reason: 'en err_$c');
      expect(stringsAr.containsKey('err_$c'), isTrue, reason: 'ar err_$c');
    }
  });
}
