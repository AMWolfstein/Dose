import 'models.dart';

/// Doses for the current local day: how many were taken and how many are expected in total
/// (taken plus those still due before midnight).
class TodaySummary {
  const TodaySummary({required this.taken, required this.total});

  final int taken;
  final int total;

  bool get isEmpty => total == 0;
}

TodaySummary todaySummary(Snapshot data, int nowMs) {
  final now = DateTime.fromMillisecondsSinceEpoch(nowMs);
  final start = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;
  final end = DateTime(now.year, now.month, now.day + 1).millisecondsSinceEpoch;

  var taken = 0;
  for (final d in data.doses) {
    if (d.takenAt >= start && d.takenAt < end) taken++;
  }

  var remaining = 0;
  for (final m in data.running) {
    final first = m.nextDueAt;
    if (first == null) continue;
    final step = m.intervalMinutes * 60000;
    if (step <= 0) continue;
    // An overdue dose still counts once; later ones follow the normal interval.
    for (var t = first; t < end; t += step) {
      if (m.endAt != null && t >= m.endAt!) break;
      remaining++;
    }
  }
  return TodaySummary(taken: taken, total: taken + remaining);
}
