import 'package:budgetfy/models/recurring_series.dart';
import 'package:budgetfy/models/transaction.dart';
import 'package:budgetfy/services/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

RecurringSeries series(
  RecurringType type,
  DateTime start, {
  DateTime? end,
  int interval = 7,
}) =>
    RecurringSeries(
      id: 'x',
      description: 'Renta',
      amount: 100,
      isIncome: false,
      category: 'Vivienda',
      type: type,
      intervalDays: interval,
      startDate: start,
      endDate: end,
    );

void main() {
  group('mensual', () {
    test('no rellena meses anteriores al inicio', () {
      final d = occurrencesBetween(
        series(RecurringType.monthly, DateTime(2026, 6, 10)),
        DateTime(2026, 1, 1),
        DateTime(2026, 12, 31),
      );
      expect(d.first, DateTime(2026, 6, 10));
      expect(d.length, 7); // jun..dic
    });

    test('sigue en años siguientes (sin fin)', () {
      final d = occurrencesBetween(
        series(RecurringType.monthly, DateTime(2026, 11, 15)),
        DateTime(2030, 1, 1),
        DateTime(2030, 12, 31),
      );
      expect(d.length, 12);
      expect(d.first, DateTime(2030, 1, 15));
    });

    test('día 31 se ajusta al último día del mes', () {
      final d = occurrencesBetween(
        series(RecurringType.monthly, DateTime(2026, 1, 31)),
        DateTime(2026, 2, 1),
        DateTime(2026, 4, 30),
      );
      expect(d, [
        DateTime(2026, 2, 28),
        DateTime(2026, 3, 31),
        DateTime(2026, 4, 30),
      ]);
    });

    test('respeta la fecha de fin', () {
      final d = occurrencesBetween(
        series(RecurringType.monthly, DateTime(2026, 11, 5),
            end: DateTime(2027, 3, 5)),
        DateTime(2026, 1, 1),
        DateTime(2030, 12, 31),
      );
      expect(d.length, 5); // nov, dic, ene, feb, mar
      expect(d.last, DateTime(2027, 3, 5));
    });
  });

  group('diario / semanal / personalizado', () {
    test('semanal mantiene el día de la semana al cruzar de año', () {
      final start = DateTime(2026, 11, 25); // miércoles
      final d = occurrencesBetween(
        series(RecurringType.weekly, start),
        DateTime(2027, 1, 1),
        DateTime(2027, 1, 31),
      );
      expect(d.every((x) => x.weekday == start.weekday), isTrue);
      expect(d.first, DateTime(2027, 1, 6));
    });

    test('cada 15 días está anclado al inicio', () {
      final d = occurrencesBetween(
        series(RecurringType.custom, DateTime(2026, 1, 1), interval: 15),
        DateTime(2026, 1, 10),
        DateTime(2026, 2, 28),
      );
      expect(d, [
        DateTime(2026, 1, 16),
        DateTime(2026, 1, 31),
        DateTime(2026, 2, 15),
      ]);
    });

    test('diario cuenta bien un año completo y no se desfasa', () {
      final d = occurrencesBetween(
        series(RecurringType.daily, DateTime(2020, 1, 1)),
        DateTime(2028, 1, 1),
        DateTime(2028, 12, 31),
      );
      expect(d.length, 366); // 2028 es bisiesto
      expect(d.toSet().length, 366);
    });

    test('rango antes del inicio no genera nada', () {
      final d = occurrencesBetween(
        series(RecurringType.daily, DateTime(2027, 1, 1)),
        DateTime(2026, 1, 1),
        DateTime(2026, 12, 31),
      );
      expect(d, isEmpty);
    });
  });
}
