import 'package:budgetfy/models/recurring_series.dart';
import 'package:budgetfy/models/transaction.dart';
import 'package:budgetfy/services/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

RecurringSeries series(
  RecurringType type,
  DateTime start, {
  DateTime? end,
  int interval = 7,
  int offset = 0,
  bool weekend = false,
}) => RecurringSeries(
  id: 'x',
  description: 'Renta',
  amount: 100,
  isIncome: false,
  category: 'Vivienda',
  type: type,
  intervalDays: interval,
  startDate: start,
  endDate: end,
  payOffsetDays: offset,
  adjustWeekend: weekend,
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
        series(
          RecurringType.monthly,
          DateTime(2026, 11, 5),
          end: DateTime(2027, 3, 5),
        ),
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

  group('quincenal (15 y fin de mes)', () {
    test('desde el 30 de nov: 15 y último día real de cada mes', () {
      final d = occurrencesBetween(
        series(RecurringType.fortnight, DateTime(2026, 11, 30)),
        DateTime(2026, 11, 1),
        DateTime(2027, 3, 31),
      );
      expect(d, [
        DateTime(2026, 11, 30),
        DateTime(2026, 12, 15),
        DateTime(2026, 12, 31),
        DateTime(2027, 1, 15),
        DateTime(2027, 1, 31),
        DateTime(2027, 2, 15),
        DateTime(2027, 2, 28),
        DateTime(2027, 3, 15),
        DateTime(2027, 3, 31),
      ]);
    });

    test('febrero bisiesto cierra el 29', () {
      final d = occurrencesBetween(
        series(RecurringType.fortnight, DateTime(2028, 1, 1)),
        DateTime(2028, 2, 1),
        DateTime(2028, 2, 29),
      );
      expect(d, [DateTime(2028, 2, 15), DateTime(2028, 2, 29)]);
    });

    test('si empieza a media quincena, la primera es la siguiente', () {
      final d = occurrencesBetween(
        series(RecurringType.fortnight, DateTime(2026, 12, 20)),
        DateTime(2026, 12, 1),
        DateTime(2027, 1, 20),
      );
      expect(d, [DateTime(2026, 12, 31), DateTime(2027, 1, 15)]);
    });
  });

  test('catorcenal: cada 14 días, mismo día de la semana', () {
    final d = occurrencesBetween(
      series(RecurringType.biweekly, DateTime(2026, 11, 20)), // viernes
      DateTime(2026, 11, 1),
      DateTime(2027, 1, 31),
    );
    expect(d.first, DateTime(2026, 11, 20));
    expect(d[1], DateTime(2026, 12, 4));
    expect(d.every((x) => x.weekday == DateTime.friday), isTrue);
    expect(d.length, 6); // 20 nov, 4 y 18 dic, 1, 15 y 29 ene
  });

  group('ajustes de día de pago', () {
    test('quincena: sábado/domingo se paga el viernes anterior', () {
      final d = occurrencesBetween(
        series(RecurringType.fortnight, DateTime(2026, 11, 15), weekend: true),
        DateTime(2026, 11, 1),
        DateTime(2027, 2, 28),
      );
      expect(d, [
        DateTime(2026, 11, 13), // dom 15 -> vie 13
        DateTime(2026, 11, 30),
        DateTime(2026, 12, 15),
        DateTime(2026, 12, 31),
        DateTime(2027, 1, 15),
        DateTime(2027, 1, 29), // dom 31 -> vie 29
        DateTime(2027, 2, 15),
        DateTime(2027, 2, 26), // dom 28 -> vie 26
      ]);
    });

    test('1 día antes y luego fin de semana (sáb 15 -> vie 14)', () {
      final d = occurrencesBetween(
        series(
          RecurringType.fortnight,
          DateTime(2027, 5, 1),
          offset: 1,
          weekend: true,
        ),
        DateTime(2027, 5, 1),
        DateTime(2027, 5, 31),
      );
      // 15 may 2027 es sábado: -1 = viernes 14. 31 may (lun) -1 = dom 30 -> vie 28.
      expect(d, [DateTime(2027, 5, 14), DateTime(2027, 5, 28)]);
    });

    test('quien cobra el día exacto también cobra el viernes', () {
      final d = occurrencesBetween(
        series(RecurringType.fortnight, DateTime(2027, 5, 1), weekend: true),
        DateTime(2027, 5, 1),
        DateTime(2027, 5, 20),
      );
      expect(d, [DateTime(2027, 5, 14)]);
    });

    test('permitir fin de semana: se paga el día exacto', () {
      final d = occurrencesBetween(
        series(RecurringType.fortnight, DateTime(2027, 5, 1)),
        DateTime(2027, 5, 1),
        DateTime(2027, 5, 20),
      );
      expect(d, [DateTime(2027, 5, 15)]);
    });

    test(
      'cambio de año: el pago del sáb 1 ene 2028 cae el vie 31 dic 2027',
      () {
        final s = series(
          RecurringType.monthly,
          DateTime(2027, 1, 1),
          weekend: true,
        );
        final y2027 = occurrencesBetween(
          s,
          DateTime(2027, 1, 1),
          DateTime(2027, 12, 31),
        );
        final y2028 = occurrencesBetween(
          s,
          DateTime(2028, 1, 1),
          DateTime(2028, 12, 31),
        );
        expect(y2027.last, DateTime(2027, 12, 31));
        expect(y2028.contains(DateTime(2027, 12, 31)), isFalse);
        expect(y2028.first.month, 2); // enero 2028 ya se pagó en 2027
        // Ningún pago se pierde ni se duplica entre los dos años.
        expect(y2027.length + y2028.length, 24);
      },
    );

    test('diario/semanal no se ajustan aunque tengan la bandera', () {
      final d = occurrencesBetween(
        series(RecurringType.daily, DateTime(2027, 5, 15), weekend: true),
        DateTime(2027, 5, 15),
        DateTime(2027, 5, 16),
      );
      expect(d, [DateTime(2027, 5, 15), DateTime(2027, 5, 16)]);
    });
  });

  group('fecha original de pagos adelantados', () {
    final quincena = series(
      RecurringType.fortnight,
      DateTime(2026, 12, 31),
      weekend: true,
    );

    test('dom 31 ene 2027 se pagó el vie 29: su fecha original es el 31', () {
      expect(
        nominalDateFor(quincena, DateTime(2027, 1, 29)),
        DateTime(2027, 1, 31),
      );
    });

    test('un pago en su fecha no se marca', () {
      expect(nominalDateFor(quincena, DateTime(2027, 1, 15)), isNull);
      expect(nominalDateFor(quincena, DateTime(2026, 12, 31)), isNull);
    });

    test(
      'con anticipo: 2 días antes del 15 de febrero (lun) = sáb 13 -> vie 12',
      () {
        final s = series(
          RecurringType.fortnight,
          DateTime(2027, 2, 1),
          offset: 2,
          weekend: true,
        );
        expect(
          occurrencesBetween(s, DateTime(2027, 2, 1), DateTime(2027, 2, 15)),
          [DateTime(2027, 2, 12)],
        );
        expect(nominalDateFor(s, DateTime(2027, 2, 12)), DateTime(2027, 2, 15));
      },
    );

    test('sin ajustes nunca hay fecha original distinta', () {
      final s = series(RecurringType.fortnight, DateTime(2027, 1, 1));
      expect(nominalDateFor(s, DateTime(2027, 1, 31)), isNull);
    });
  });
}
