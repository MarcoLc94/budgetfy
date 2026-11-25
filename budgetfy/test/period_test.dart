import 'package:budgetfy/core/period.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('semanal: lunes a domingo y cruza de año', () {
    const c = PeriodConfig(PeriodType.weekly);
    final p = c.containing(DateTime(2026, 12, 31)); // jueves
    expect(p, Period(DateTime(2026, 12, 28), DateTime(2027, 1, 3)));
    expect(c.shift(p, 1), Period(DateTime(2027, 1, 4), DateTime(2027, 1, 10)));
  });

  test('quincenal: 1–15 y 16–fin, febrero y cambio de año', () {
    const c = PeriodConfig(PeriodType.fortnight);
    final p = c.containing(DateTime(2027, 2, 20));
    expect(p, Period(DateTime(2027, 2, 16), DateTime(2027, 2, 28)));
    expect(c.shift(p, 1), Period(DateTime(2027, 3, 1), DateTime(2027, 3, 15)));
    final dic = c.containing(DateTime(2026, 12, 20));
    expect(
      c.shift(dic, 1),
      Period(DateTime(2027, 1, 1), DateTime(2027, 1, 15)),
    );
    expect(
      c.shift(dic, -3),
      Period(DateTime(2026, 11, 1), DateTime(2026, 11, 15)),
    );
  });

  test('catorcenal anclado al día de pago, también hacia atrás', () {
    final c = PeriodConfig(
      PeriodType.biweekly,
      biweeklyAnchor: DateTime(2026, 11, 20),
    );
    expect(
      c.containing(DateTime(2026, 11, 25)),
      Period(DateTime(2026, 11, 20), DateTime(2026, 12, 3)),
    );
    expect(
      c.containing(DateTime(2026, 11, 19)),
      Period(DateTime(2026, 11, 6), DateTime(2026, 11, 19)),
    );
    final p = c.containing(DateTime(2026, 12, 25));
    expect(p.days, 14);
    expect(daysBetween(DateTime(2026, 11, 20), p.start) % 14, 0);
  });

  test('mensual y diario', () {
    const m = PeriodConfig(PeriodType.monthly);
    expect(
      m.shift(m.containing(DateTime(2026, 11, 25)), 2),
      Period(DateTime(2027, 1, 1), DateTime(2027, 1, 31)),
    );
    const d = PeriodConfig(PeriodType.daily);
    expect(
      d.shift(d.containing(DateTime(2026, 12, 31)), 1),
      Period(DateTime(2027, 1, 1), DateTime(2027, 1, 1)),
    );
  });

  test('personalizado se desplaza por su propia duración', () {
    final c = PeriodConfig(
      PeriodType.custom,
      custom: Period(DateTime(2026, 11, 25), DateTime(2026, 12, 15)),
    );
    final p = c.containing(DateTime(2026, 1, 1));
    expect(p.days, 21);
    expect(c.shift(p, 1), Period(DateTime(2026, 12, 16), DateTime(2027, 1, 5)));
  });
}
