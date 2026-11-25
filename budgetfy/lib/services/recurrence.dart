import 'dart:math' as math;
import '../models/recurring_series.dart';
import '../models/transaction.dart';

/// Fechas (a medianoche local) en que ocurre [s] entre [from] y [to],
/// ambos días incluidos, respetando su inicio y su fin opcional.
///
/// La aritmética de días se hace en UTC para que los cambios de horario no
/// desfasen las repeticiones diarias/semanales.
List<DateTime> occurrencesBetween(
  RecurringSeries s,
  DateTime from,
  DateTime to,
) {
  DateTime utcDay(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  final start = utcDay(s.startDate);
  var lo = utcDay(from);
  if (start.isAfter(lo)) lo = start;
  var hi = utcDay(to);
  if (s.endDate != null && utcDay(s.endDate!).isBefore(hi)) {
    hi = utcDay(s.endDate!);
  }
  if (lo.isAfter(hi)) return const [];

  final out = <DateTime>[];
  if (s.type == RecurringType.fortnight) {
    // Quincena: día 15 y último día de cada mes (28/29/30/31 según el mes).
    var y = lo.year;
    var m = lo.month;
    while (true) {
      final mid = DateTime.utc(y, m, 15);
      final last = DateTime.utc(y, m + 1, 0);
      if (mid.isAfter(hi)) break;
      if (!mid.isBefore(lo)) out.add(mid);
      if (last.isAfter(hi)) break;
      if (!last.isBefore(lo)) out.add(last);
      m++;
      if (m > 12) {
        m = 1;
        y++;
      }
    }
  } else if (s.type == RecurringType.monthly) {
    var y = lo.year;
    var m = lo.month;
    while (true) {
      final lastDay = DateTime.utc(y, m + 1, 0).day;
      final d = DateTime.utc(y, m, math.min(start.day, lastDay));
      if (d.isAfter(hi)) break;
      if (!d.isBefore(lo)) out.add(d);
      m++;
      if (m > 12) {
        m = 1;
        y++;
      }
    }
  } else {
    final step = switch (s.type) {
      RecurringType.daily => 1,
      RecurringType.weekly => 7,
      RecurringType.biweekly => 14,
      _ => math.max(1, s.intervalDays),
    };
    final offset = lo.difference(start).inDays;
    final k = (offset + step - 1) ~/ step;
    var d = start.add(Duration(days: k * step));
    while (!d.isAfter(hi)) {
      out.add(d);
      d = d.add(Duration(days: step));
    }
  }
  return out.map((u) => DateTime(u.year, u.month, u.day)).toList();
}
