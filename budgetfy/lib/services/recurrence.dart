import 'dart:math' as math;
import '../models/recurring_series.dart';
import '../models/transaction.dart';

/// Frecuencias en las que se puede ajustar el día de pago (sueldos).
bool supportsPayAdjust(RecurringType t) =>
    t == RecurringType.fortnight ||
    t == RecurringType.biweekly ||
    t == RecurringType.monthly;

/// Fechas reales de pago (a medianoche local) de [s] entre [from] y [to],
/// ambos días incluidos.
///
/// Primero se calcula la fecha "nominal" (p. ej. el 15) y luego se ajusta:
/// se restan [RecurringSeries.payOffsetDays] y, si
/// [RecurringSeries.adjustWeekend], un sábado/domingo pasa al viernes
/// anterior. El ajuste solo mueve hacia atrás, así que se buscan nominales
/// hasta unos días después de [to] y se filtra por la fecha ya ajustada:
/// cada pago cae en exactamente un año (sin duplicados ni huecos).
List<DateTime> occurrencesBetween(
  RecurringSeries s,
  DateTime from,
  DateTime to,
) {
  if (!_hasAdjust(s)) return _nominalBetween(s, from, to);

  final maxShift = s.payOffsetDays + (s.adjustWeekend ? 2 : 0);
  final lo = DateTime(from.year, from.month, from.day);
  final hi = DateTime(to.year, to.month, to.day);
  final out = <DateTime>[];
  for (final n in _nominalBetween(
    s,
    from,
    DateTime(to.year, to.month, to.day + maxShift),
  )) {
    final d = _adjusted(s, n);
    if (!d.isBefore(lo) && !d.isAfter(hi)) out.add(d);
  }
  return out;
}

bool _hasAdjust(RecurringSeries s) =>
    supportsPayAdjust(s.type) && (s.payOffsetDays > 0 || s.adjustWeekend);

/// Fecha real de pago para la fecha nominal [n].
DateTime _adjusted(RecurringSeries s, DateTime n) {
  var d = DateTime(n.year, n.month, n.day - s.payOffsetDays);
  if (s.adjustWeekend) {
    if (d.weekday == DateTime.saturday) {
      d = DateTime(d.year, d.month, d.day - 1);
    } else if (d.weekday == DateTime.sunday) {
      d = DateTime(d.year, d.month, d.day - 2);
    }
  }
  return d;
}

/// Si el pago de [s] que cae el [paid] fue adelantado (por anticipo o por
/// fin de semana), devuelve su fecha nominal original; si no, null.
DateTime? nominalDateFor(RecurringSeries s, DateTime paid) {
  if (!_hasAdjust(s)) return null;
  final d = DateTime(paid.year, paid.month, paid.day);
  final maxShift = s.payOffsetDays + (s.adjustWeekend ? 2 : 0);
  for (final n in _nominalBetween(
    s,
    d,
    DateTime(d.year, d.month, d.day + maxShift),
  )) {
    if (_adjusted(s, n) == d) return n == d ? null : n;
  }
  return null;
}

/// Fechas nominales (sin ajustes de pago) de [s] entre [from] y [to].
/// La aritmética de días se hace en UTC para que los cambios de horario no
/// desfasen las repeticiones diarias/semanales.
List<DateTime> _nominalBetween(RecurringSeries s, DateTime from, DateTime to) {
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
