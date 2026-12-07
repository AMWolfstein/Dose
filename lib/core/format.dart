import 'package:intl/intl.dart';

import '../l10n/s.dart';

/// Locale-aware formatting. Timestamps are epoch milliseconds (UTC) and are shown in the
/// device's current time zone, so a time-zone change is reflected on the next rebuild.
class Fmt {
  const Fmt(this.s, this.nowMs);

  final S s;
  final int nowMs;

  String get _loc => s.code;

  static const _arabicDigits = [
    '٠',
    '١',
    '٢',
    '٣',
    '٤',
    '٥',
    '٦',
    '٧',
    '٨',
    '٩',
  ];

  /// Converts ASCII digits to Arabic-Indic digits when the UI is Arabic.
  String digits(String input) {
    if (!s.isArabic) return input;
    final b = StringBuffer();
    for (final unit in input.codeUnits) {
      b.write(
        unit >= 0x30 && unit <= 0x39
            ? _arabicDigits[unit - 0x30]
            : String.fromCharCode(unit),
      );
    }
    return b.toString();
  }

  String number(int n) => digits(n.toString());

  /// `HH:MM:SS` for a non-negative millisecond span. Hours may exceed two digits.
  String countdown(int spanMs) {
    final total = (spanMs < 0 ? -spanMs : spanMs) ~/ 1000;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final sec = total % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return digits('${two(h)}:${two(m)}:${two(sec)}');
  }

  /// A compact span such as "1 d 4 h", "8 h", "1 h 30 min". Uses the two largest non-zero units.
  String duration(int minutes) {
    var rest = minutes < 0 ? -minutes : minutes;
    final d = rest ~/ 1440;
    rest -= d * 1440;
    final h = rest ~/ 60;
    final m = rest - h * 60;
    final parts = <String>[];
    if (d > 0) parts.add(s.t('dur_d', {'n': number(d)}));
    if (h > 0) parts.add(s.t('dur_h', {'n': number(h)}));
    if (m > 0 && d == 0) parts.add(s.t('dur_min', {'n': number(m)}));
    if (parts.isEmpty) parts.add(s.t('dur_min', {'n': number(0)}));
    return parts.take(2).join(' ');
  }

  String every(int intervalMinutes) =>
      s.t('every', {'d': duration(intervalMinutes)});

  String time(int ms) =>
      DateFormat.jm(_loc).format(DateTime.fromMillisecondsSinceEpoch(ms));

  String date(int ms) =>
      DateFormat.yMMMd(_loc).format(DateTime.fromMillisecondsSinceEpoch(ms));

  DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  /// "Today", "Tomorrow", "Yesterday" or a short date.
  String dayLabel(int ms) {
    final d = _day(DateTime.fromMillisecondsSinceEpoch(ms));
    final today = _day(DateTime.fromMillisecondsSinceEpoch(nowMs));
    final diff = DateTime.utc(
      d.year,
      d.month,
      d.day,
    ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    return switch (diff) {
      0 => s.t('today'),
      1 => s.t('tomorrow'),
      -1 => s.t('yesterday'),
      _ => DateFormat.MMMd(_loc).format(d),
    };
  }

  /// "Today, 9:30 PM".
  String dayTime(int ms) => '${dayLabel(ms)}, ${time(ms)}';

  /// Just the time for today, otherwise day and time. Short enough for card headers.
  String whenShort(int ms) =>
      dayLabel(ms) == s.t('today') ? time(ms) : dayTime(ms);

  /// Full date with time, for details such as backup export time.
  String dateTime(int ms) =>
      DateFormat.yMMMd(_loc)
          .add_jm()
          .format(DateTime.fromMillisecondsSinceEpoch(ms));

  /// Heading used by the history list: "Today", "Yesterday" or a full date.
  String sectionDay(int ms) {
    final label = dayLabel(ms);
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final today = DateTime.fromMillisecondsSinceEpoch(nowMs);
    final near =
        _day(d) == _day(today) ||
        label == s.t('yesterday') ||
        label == s.t('tomorrow');
    return near ? label : DateFormat.yMMMEd(_loc).format(d);
  }
}
