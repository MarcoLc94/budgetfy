/// Tipos de periodo y cálculo de rangos de fechas (días completos, ambos
/// extremos incluidos). Toda la aritmética de días se hace con
/// `DateTime(y, m, d + n)` / UTC para no desfasarse con cambios de horario.
enum PeriodType { daily, weekly, fortnight, biweekly, monthly, custom }

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
int daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(
      b.year,
      b.month,
      b.day,
    ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

class Period {
  final DateTime start;
  final DateTime end;

  Period(DateTime start, DateTime end) : start = dayOf(start), end = dayOf(end);

  int get days => daysBetween(start, end) + 1;

  bool contains(DateTime d) {
    final x = dayOf(d);
    return !x.isBefore(start) && !x.isAfter(end);
  }

  /// Fecha central (para decidir a qué año "pertenece" el periodo).
  DateTime get middle => addDays(start, days ~/ 2);

  List<DateTime> get dayList => [
    for (var i = 0; i < days; i++) addDays(start, i),
  ];

  @override
  bool operator ==(Object other) =>
      other is Period && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'Period($start → $end)';
}

/// Configuración necesaria para calcular periodos que no son de calendario.
class PeriodConfig {
  final PeriodType type;

  /// Un día de pago de referencia para el catorcenal.
  final DateTime? biweeklyAnchor;

  /// Rango del periodo personalizado.
  final Period? custom;

  const PeriodConfig(this.type, {this.biweeklyAnchor, this.custom});

  /// Periodo que contiene [date].
  Period containing(DateTime date) {
    final d = dayOf(date);
    switch (type) {
      case PeriodType.daily:
        return Period(d, d);
      case PeriodType.weekly:
        final monday = addDays(d, -(d.weekday - 1));
        return Period(monday, addDays(monday, 6));
      case PeriodType.fortnight:
        return d.day <= 15
            ? Period(
              DateTime(d.year, d.month, 1),
              DateTime(d.year, d.month, 15),
            )
            : Period(
              DateTime(d.year, d.month, 16),
              DateTime(d.year, d.month + 1, 0),
            );
      case PeriodType.biweekly:
        final anchor = dayOf(biweeklyAnchor ?? DateTime(d.year, 1, 1));
        final k = (daysBetween(anchor, d) / 14).floor();
        final start = addDays(anchor, k * 14);
        return Period(start, addDays(start, 13));
      case PeriodType.monthly:
        return Period(
          DateTime(d.year, d.month, 1),
          DateTime(d.year, d.month + 1, 0),
        );
      case PeriodType.custom:
        return custom ?? Period(d, addDays(d, 14));
    }
  }

  /// El periodo [n] posiciones después de [p] (n negativo = antes).
  Period shift(Period p, int n) {
    if (n == 0) return p;
    switch (type) {
      case PeriodType.daily:
        return Period(addDays(p.start, n), addDays(p.end, n));
      case PeriodType.weekly:
        return Period(addDays(p.start, 7 * n), addDays(p.end, 7 * n));
      case PeriodType.biweekly:
        return Period(addDays(p.start, 14 * n), addDays(p.end, 14 * n));
      case PeriodType.fortnight:
        // Índice global de quincena: 2 por mes.
        final idx =
            (p.start.year * 12 + p.start.month - 1) * 2 +
            (p.start.day <= 15 ? 0 : 1) +
            n;
        final monthIdx = idx ~/ 2; // idx siempre positivo para años reales
        final y = monthIdx ~/ 12;
        final m = monthIdx % 12 + 1;
        return idx.isEven
            ? Period(DateTime(y, m, 1), DateTime(y, m, 15))
            : Period(DateTime(y, m, 16), DateTime(y, m + 1, 0));
      case PeriodType.monthly:
        final s = DateTime(p.start.year, p.start.month + n, 1);
        return Period(s, DateTime(s.year, s.month + 1, 0));
      case PeriodType.custom:
        final len = p.days;
        return Period(addDays(p.start, len * n), addDays(p.end, len * n));
    }
  }
}
