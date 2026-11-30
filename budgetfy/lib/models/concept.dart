import 'pantry.dart';
import 'transaction.dart';

/// Concepto (categoría) de ingreso o gasto. Los movimientos guardan el
/// nombre del concepto, así que renombrar uno actualiza también sus
/// movimientos (ver DatabaseService.renameCategory).
class Concept {
  final int? id;
  final String name;
  final bool isIncome;

  /// Viene con la app (su nombre se traduce al inglés y no se renombra).
  final bool isSystem;

  /// Oculto del selector; los movimientos que ya lo usan lo conservan.
  final bool hidden;

  const Concept({
    this.id,
    required this.name,
    required this.isIncome,
    this.isSystem = false,
    this.hidden = false,
  });

  /// "Ahorro" (se separa del gasto) y "Despensa" (sus gastos son los fondos
  /// del módulo Despensa) tienen un significado especial: no se pueden
  /// ocultar ni renombrar.
  bool get isLocked =>
      !isIncome && (name == kSavingsCategory || name == kPantryCategory);

  Map<String, dynamic> toMap() => {
    if (id != null) 'id': id,
    'name': name,
    'is_income': isIncome ? 1 : 0,
    'is_system': isSystem ? 1 : 0,
    'hidden': hidden ? 1 : 0,
  };

  factory Concept.fromMap(Map<String, dynamic> m) => Concept(
    id: m['id'] as int?,
    name: m['name'] as String,
    isIncome: m['is_income'] == 1,
    isSystem: m['is_system'] == 1,
    hidden: m['hidden'] == 1,
  );
}

/// Conceptos que vienen con la app (nombre canónico en español).
const kDefaultIncomeCategories = [
  'Salario',
  'Freelance',
  'Inversión',
  'Bono',
  'Préstamo',
  'Pensión',
  'Venta',
  'Reembolso',
  'Regalo',
  'Otro',
];

const kDefaultExpenseCategories = [
  'Comida',
  kPantryCategory,
  'Transporte',
  'Vivienda',
  'Entretenimiento',
  'Salud',
  'Compras',
  'Educación',
  'Servicios',
  'Pago de deuda',
  'Tarjeta de crédito',
  'Mascotas',
  kSavingsCategory,
  'Otro',
];
