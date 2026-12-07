import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'strings_ar.dart';
import 'strings_en.dart';

/// App strings for English and Arabic. A test (test/strings_test.dart) checks that every key
/// used in the code exists in both tables and that Arabic has every English key.
class S {
  const S(this.locale);

  final Locale locale;

  static const LocalizationsDelegate<S> delegate = _SDelegate();
  static const supportedLocales = [Locale('en'), Locale('ar')];

  static S of(BuildContext context) =>
      Localizations.of<S>(context, S) ?? const S(Locale('en'));

  bool get isArabic => locale.languageCode == 'ar';
  String get code => isArabic ? 'ar' : 'en';

  /// Looks up [key], falling back to English and then to the key itself.
  /// `{name}` placeholders are replaced from [args].
  String t(String key, [Map<String, Object>? args]) {
    final table = isArabic ? stringsAr : stringsEn;
    var value = table[key] ?? stringsEn[key] ?? key;
    if (args != null) {
      args.forEach(
        (name, v) => value = value.replaceAll('{$name}', v.toString()),
      );
    }
    return value;
  }

  /// Picks the plural form `<base>_one|two|few|many|other` for [n].
  /// English uses one/other. Arabic uses one (1), two (2), few (3 to 10), many (11 to 99), other.
  String plural(String base, int n, [Map<String, Object>? args]) {
    final category = _category(n);
    final table = isArabic ? stringsAr : stringsEn;
    final key = table.containsKey('${base}_$category')
        ? '${base}_$category'
        : '${base}_other';
    return t(key, {'n': n, ...?args});
  }

  String _category(int n) {
    if (!isArabic) return n == 1 ? 'one' : 'other';
    if (n == 1) return 'one';
    if (n == 2) return 'two';
    final mod100 = n % 100;
    if (mod100 >= 3 && mod100 <= 10) return 'few';
    if (mod100 >= 11 && mod100 <= 99) return 'many';
    return 'other';
  }
}

class _SDelegate extends LocalizationsDelegate<S> {
  const _SDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'ar';

  @override
  Future<S> load(Locale locale) => SynchronousFuture<S>(S(locale));

  @override
  bool shouldReload(covariant LocalizationsDelegate<S> old) => false;
}
