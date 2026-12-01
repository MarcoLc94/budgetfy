import 'package:budgetfy/core/app_theme.dart';
import 'package:budgetfy/models/transaction.dart';
import 'package:budgetfy/providers/finance_provider.dart';
import 'package:budgetfy/providers/settings_provider.dart';
import 'package:budgetfy/services/database_service.dart';
import 'package:budgetfy/widgets/common/paid_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

final day = DateTime.now();

Future<int> tx(
  String d,
  double amount, {
  bool income = false,
  bool paid = true,
}) async {
  final db = await DatabaseService.database;
  return db.insert(
    'transactions',
    Transaction(
      description: d,
      amount: amount,
      isIncome: income,
      date: day,
      isPaid: paid,
    ).toMap(),
  );
}

Future<void> reset() async {
  await DatabaseService.closeForTest();
  await databaseFactory.deleteDatabase(
    join(await getDatabasesPath(), DatabaseService.fileName),
  );
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  DatabaseService.fileName = 't_allocations.db';

  group('pagos con origen', () {
    late FinanceProvider f;
    late int a, b, c, deuda;

    setUp(() async {
      await reset();
      a = await tx('Ingreso A', 300, income: true);
      b = await tx('Ingreso B', 300, income: true);
      c = await tx('Ingreso C', 300, income: true, paid: false);
      deuda = await tx('Deuda', 150, paid: false);
      f = FinanceProvider();
      await f.loadYear(day.year);
    });
    tearDown(DatabaseService.closeForTest);

    Transaction byId(int id) => f.transactions.firstWhere((t) => t.id == id);

    test(
      'pagar 150 con el ingreso A: deuda saldada, A usado parcial',
      () async {
        final sources = await DatabaseService.incomeSources();
        // C no está recibido: no se ofrece.
        expect(sources.map((s) => s.txId), containsAll([a, b]));
        expect(sources.map((s) => s.txId), isNot(contains(c)));

        await f.payWith(byId(deuda), {a: 150});
        expect(byId(deuda).isPaid, isTrue);
        expect(f.isSettled(byId(deuda)), isTrue);
        expect(f.isPartlyUsed(byId(a)), isTrue);
        expect(f.remainingOf(byId(a)), 150);
        expect(f.isPartlyUsed(byId(b)), isFalse);
        expect(f.sourcesOf(byId(deuda)).single.incomeTxId, a);
        expect(f.paidWith(byId(a)).single.expenseTxId, deuda);
        // Los totales no cambian: solo hay trazabilidad.
        expect(f.totalIncome, 900);
        expect(f.totalExpenses, 150);
      },
    );

    test('no se toma más de lo libre ni más que la deuda', () async {
      final otra = await tx('Otra', 250, paid: false);
      await f.loadYear(day.year);
      await f.payWith(byId(deuda), {a: 150});
      // A solo tiene 150 libres.
      expect(() => f.payWith(byId(otra), {a: 200}), throwsStateError);
      // Cubrir más que la deuda.
      expect(() => f.payWith(byId(deuda), {b: 200}), throwsStateError);
      // Repartido entre A y B.
      await f.payWith(byId(otra), {a: 150, b: 100});
      expect(f.remainingOf(byId(a)), 0);
      expect(f.remainingOf(byId(b)), 200);
      expect((await DatabaseService.incomeSources()).map((s) => s.txId), [b]);
    });

    test('ingresos del más viejo al más reciente', () async {
      final db = await DatabaseService.database;
      await db.update(
        'transactions',
        {'date': day.subtract(const Duration(days: 10)).toIso8601String()},
        where: 'id = ?',
        whereArgs: [b],
      );
      final ids = (await DatabaseService.incomeSources()).map((x) => x.txId);
      expect(ids.toList(), [b, a]);
    });

    test(
      'abono parcial: los 10 que quedan se aplican a una deuda de 1000',
      () async {
        final grande = await tx('Préstamo', 1000, paid: false);
        await f.loadYear(day.year);
        await f.payWith(byId(deuda), {a: 150});
        await f.payWith(byId(grande), {a: 140}); // A queda con 10
        expect(f.remainingOf(byId(a)), 10);
        expect(byId(grande).isPaid, isFalse);
        expect(f.isPartlyPaid(byId(grande)), isTrue);
        expect(f.pendingAmount(byId(grande)), 860);

        // Aplicar los 10 restantes (se reemplazan los vínculos del gasto:
        // se eligen otra vez los de antes + lo nuevo).
        await f.payWith(byId(grande), {a: 150});
        expect(f.remainingOf(byId(a)), 0);
        expect(f.pendingAmount(byId(grande)), 850);
        expect(f.isPartlyPaid(byId(grande)), isTrue);
        // Real: lo abonado ya salió.
        expect(f.realAmount(byId(grande)), 150);
        expect((await DatabaseService.incomeSources()).map((x) => x.txId), [b]);

        // Si se cubre el total, queda pagado (saldado).
        final c2 = await tx('Extra', 700, income: true);
        await f.loadYear(day.year);
        await f.payWith(byId(grande), {a: 150, b: 300, c2: 550});
        expect(byId(grande).isPaid, isTrue);
        expect(f.isSettled(byId(grande)), isTrue);
        expect(f.pendingAmount(byId(grande)), 0);
      },
    );

    test('balance real previo descuenta abonos a deudas pendientes', () async {
      await f.payWith(byId(deuda), {a: 100}); // abono, sigue pendiente
      final tomorrow = DateTime(day.year, day.month, day.day + 1);
      // Recibidos: A 300 + B 300 = 600; abonado 100.
      expect(
        await DatabaseService.balanceBefore(tomorrow, paidOnly: true),
        500,
      );
      // Esperado: 900 − 150 (C también cuenta).
      expect(await DatabaseService.balanceBefore(tomorrow), 750);
    });

    test(
      'un gasto ya pagado sigue pagado aunque el origen cubra una parte',
      () async {
        await f.setPaid(byId(deuda), true);
        await f.payWith(byId(deuda), {a: 50});
        expect(byId(deuda).isPaid, isTrue);
        expect(f.sourcesOf(byId(deuda)).single.amount, 50);
      },
    );

    test('volver a pendiente o borrar libera el ingreso', () async {
      await f.payWith(byId(deuda), {a: 150});
      await f.setPaid(byId(deuda), false);
      expect(f.isPartlyUsed(byId(a)), isFalse);
      await f.loadYear(day.year);
      expect(f.remainingOf(byId(a)), 300);

      await f.payWith(byId(deuda), {a: 150});
      await f.delete(a);
      expect(f.sourcesOf(byId(deuda)), isEmpty);
      // Sigue pagada, solo sin origen.
      expect(byId(deuda).isPaid, isTrue);
      expect(f.isSettled(byId(deuda)), isFalse);
    });

    test('quitar origen deja la deuda pagada sin trazabilidad', () async {
      await f.payWith(byId(deuda), {a: 150});
      await f.clearSources(byId(deuda));
      expect(byId(deuda).isPaid, isTrue);
      expect(f.isSettled(byId(deuda)), isFalse);
      expect(f.remainingOf(byId(a)), 300);
    });

    test(
      'bajar el monto recorta el vínculo; cambiar de tipo lo quita',
      () async {
        await f.payWith(byId(deuda), {a: 150});
        await f.update(byId(deuda).copyWith(amount: 100));
        expect(f.sourcesOf(byId(deuda)).single.amount, 100);
        expect(f.remainingOf(byId(a)), 200);
        await f.update(byId(a).copyWith(amount: 60));
        expect(f.sourcesOf(byId(deuda)).single.amount, 60);
        await f.update(byId(deuda).copyWith(isIncome: true));
        expect(f.paidWith(byId(a)), isEmpty);
      },
    );

    test('el respaldo conserva los vínculos', () async {
      await f.payWith(byId(deuda), {a: 150});
      final backup = await DatabaseService.exportAll();
      await f.setPaid(byId(deuda), false);
      await f.importBackup(backup);
      expect(f.isSettled(byId(deuda)), isTrue);
      expect(f.remainingOf(byId(a)), 150);
    });
  });

  for (final width in [320.0, 360.0]) {
    testWidgets(
      'chips Saldada / Usado parcial / Usado y aviso opcional a $width px',
      (tester) async {
        final st = SettingsProvider();
        final f = FinanceProvider();
        late int a, b, deuda, otra;
        await tester.runAsync(() async {
          await reset();
          a = await tx('Quincena', 300, income: true);
          b = await tx('Bono', 100, income: true);
          deuda = await tx('Tarjeta', 150, paid: false);
          otra = await tx('Luz', 100, paid: false);
          SharedPreferences.setMockInitialValues({});
          await st.load();
          await f.loadYear(day.year);
        });
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        Transaction t(int id) => f.transactions.firstWhere((x) => x.id == id);
        Future<void> settle() async {
          for (var i = 0; i < 20; i++) {
            await tester.runAsync(
              () => Future.delayed(const Duration(milliseconds: 30)),
            );
            await tester.pump();
          }
        }

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: st),
              ChangeNotifierProvider.value(value: f),
            ],
            child: MaterialApp(
              theme: AppTheme.dark,
              home: Scaffold(
                body: Consumer<FinanceProvider>(
                  builder:
                      (_, fin, _) => Column(
                        children: [
                          for (final id in [a, b, deuda, otra])
                            Row(
                              children: [
                                Expanded(child: Text(t(id).description)),
                                PaidChip(transaction: t(id)),
                              ],
                            ),
                        ],
                      ),
                ),
              ),
            ),
          ),
        );
        expect(find.text('Pendiente'), findsNWidgets(2));

        // Tocar "Pendiente" paga al instante (sin obligar) y ofrece elegir.
        await tester.tap(find.text('Pendiente').first);
        await settle();
        expect(t(deuda).isPaid, isTrue);
        await tester.pump(const Duration(milliseconds: 500)); // entra el aviso
        expect(find.text('¿Con qué?'), findsOneWidget);
        expect(find.text('Pagado'), findsOneWidget); // sin origen: como antes

        // Elegir: abre la hoja y paga con la quincena.
        await tester.tap(find.text('¿Con qué?'));
        await tester.pump(const Duration(milliseconds: 500));
        await settle();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('¿Con qué lo pagaste?'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.textContaining('Quincena').last);
        await tester.pump();
        expect(find.text('Toma \$150.00'), findsOneWidget);
        await tester.tap(find.text('Pagar'));
        await settle();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Saldada'), findsOneWidget);
        expect(find.text('Usado parcial'), findsOneWidget);

        // El bono se usa completo para la luz → "Usado".
        await tester.runAsync(() => f.payWith(t(otra), {b: 100}));
        await settle();
        expect(find.text('Usado'), findsOneWidget);
        expect(find.text('Saldada'), findsNWidgets(2));
        expect(tester.takeException(), isNull);
        await tester.runAsync(DatabaseService.closeForTest);
      },
    );
  }
}
