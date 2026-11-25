import 'package:flutter/foundation.dart';
import '../models/concept.dart';
import '../services/database_service.dart';

/// Catálogo de conceptos de ingreso/gasto.
class ConceptProvider extends ChangeNotifier {
  List<Concept> _all = [];
  bool _loaded = false;

  ConceptProvider();

  /// Catálogo fijo, para pruebas de pantalla sin base de datos.
  @visibleForTesting
  ConceptProvider.withConcepts(List<Concept> concepts)
      : _all = concepts,
        _loaded = true;

  bool get loaded => _loaded;

  /// Visibles para elegir en la hoja de movimiento.
  List<Concept> active(bool isIncome) =>
      _all.where((c) => c.isIncome == isIncome && !c.hidden).toList();

  /// Todos (incluye ocultos), para la pantalla de Conceptos.
  List<Concept> all(bool isIncome) =>
      _all.where((c) => c.isIncome == isIncome).toList();

  Future<void> load() async {
    try {
      _all = await DatabaseService.getCategories();
    } catch (e) {
      debugPrint('No se pudieron cargar los conceptos: $e');
      _all = [];
    }
    _loaded = true;
    notifyListeners();
  }

  Future<Concept> create(String name, bool isIncome) async {
    final c = await DatabaseService.addCategory(name, isIncome);
    await load();
    return c;
  }

  Future<void> rename(Concept c, String newName) async {
    await DatabaseService.renameCategory(c, newName);
    await load();
  }

  Future<void> setHidden(Concept c, bool hidden) async {
    await DatabaseService.setCategoryHidden(c, hidden);
    await load();
  }

  /// ¿Ya existe un concepto con ese nombre (sin importar mayúsculas)?
  bool exists(String name, bool isIncome) {
    final n = name.trim().toLowerCase();
    return _all.any((c) => c.isIncome == isIncome && c.name.toLowerCase() == n);
  }
}
