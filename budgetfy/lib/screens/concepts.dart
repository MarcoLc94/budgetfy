import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/app_strings.dart';
import '../core/app_theme.dart';
import '../core/pantry_strings.dart';
import '../models/pantry.dart';
import '../models/concept.dart';
import '../providers/concept_provider.dart';
import '../providers/finance_provider.dart';
import '../providers/settings_provider.dart';
import '../services/database_service.dart';
import '../widgets/common/concept_dialog.dart';

/// Catálogo de conceptos: ver por ingresos/gastos, buscar, crear, renombrar
/// y ocultar/mostrar.
class ConceptsScreen extends StatefulWidget {
  const ConceptsScreen({super.key});

  @override
  State<ConceptsScreen> createState() => _ConceptsScreenState();
}

class _ConceptsScreenState extends State<ConceptsScreen> {
  bool _isIncome = false;
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    await showCreateConceptDialog(
      context,
      initialName: _query.text.trim(),
      initialIsIncome: _isIncome,
    );
    if (mounted) setState(() => _query.clear());
  }

  Future<void> _rename(Concept c) async {
    final concepts = context.read<ConceptProvider>();
    final finance = context.read<FinanceProvider>();
    final usage = await DatabaseService.categoryUsage(c);
    if (!mounted) return;
    final name = await showRenameConceptDialog(
      context,
      concept: c,
      usage: usage,
    );
    if (name == null) return;
    await concepts.rename(c, name);
    // Los movimientos en memoria también traen el nombre viejo.
    await finance.loadYear(finance.year);
  }

  Future<void> _toggleHidden(Concept c) async {
    await context.read<ConceptProvider>().setHidden(c, !c.hidden);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>().strings;
    final concepts = context.watch<ConceptProvider>();
    final q = normalizeForSearch(_query.text);
    final list =
        concepts
            .all(_isIncome)
            .where(
              (c) =>
                  q.isEmpty ||
                  normalizeForSearch(c.name).contains(q) ||
                  normalizeForSearch(s.categoryLabel(c.name)).contains(q),
            )
            .toList()
          // Visibles primero; luego alfabético.
          ..sort((a, b) {
            if (a.hidden != b.hidden) return a.hidden ? 1 : -1;
            return normalizeForSearch(
              s.categoryLabel(a.name),
            ).compareTo(normalizeForSearch(s.categoryLabel(b.name)));
          });
    final typed = _query.text.trim();
    final canCreate = typed.isNotEmpty && !concepts.exists(typed, _isIncome);

    return Scaffold(
      backgroundColor: AppColors.darkBg,
      appBar: AppBar(
        backgroundColor: AppColors.darkBg,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: AppColors.textPrimary,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          s.concepts,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: _TypeTabs(
              isIncome: _isIncome,
              s: s,
              onChanged: (v) => setState(() => _isIncome = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _query,
              onChanged: (_) => setState(() {}),
              style: TextStyle(color: AppColors.textPrimary),
              decoration: InputDecoration(
                hintText: s.searchOrCreateConcept,
                prefixIcon: Icon(
                  Icons.search_rounded,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
              children: [
                if (canCreate)
                  _CreateTile(
                    label: s.createConceptNamed(typed),
                    onTap: _create,
                  ),
                for (final c in list)
                  _ConceptTile(
                    concept: c,
                    s: s,
                    onRename: () => _rename(c),
                    onToggleHidden: () => _toggleHidden(c),
                  ),
                if (list.isEmpty && !canCreate)
                  Padding(
                    padding: const EdgeInsets.only(top: 32),
                    child: Center(
                      child: Text(
                        s.noConceptMatch,
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        backgroundColor: AppColors.primaryPurple,
        foregroundColor: AppColors.onPrimary,
        icon: const Icon(Icons.add),
        label: Text(
          s.newConcept,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}

class _TypeTabs extends StatelessWidget {
  final bool isIncome;
  final Strings s;
  final void Function(bool) onChanged;

  const _TypeTabs({
    required this.isIncome,
    required this.s,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    Widget tab(bool income) {
      final selected = isIncome == income;
      final color = income ? AppColors.incomeGreen : AppColors.expenseRed;
      return Expanded(
        child: GestureDetector(
          onTap: () => onChanged(income),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: BoxDecoration(
              color: selected ? color.withValues(alpha: 0.15) : null,
              borderRadius: BorderRadius.circular(10),
              border:
                  selected
                      ? Border.all(color: color.withValues(alpha: 0.4))
                      : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  income
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded,
                  size: 18,
                  color: selected ? color : AppColors.textSecondary,
                ),
                const SizedBox(width: 6),
                Text(
                  income ? s.income : s.expenses,
                  style: TextStyle(
                    color: selected ? color : AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.cardBg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [tab(false), tab(true)]),
    );
  }
}

class _CreateTile extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _CreateTile({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.primaryPurple.withValues(alpha: 0.12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: AppColors.primaryPurple.withValues(alpha: 0.6),
          ),
        ),
        child: ListTile(
          onTap: onTap,
          leading: Icon(Icons.add_rounded, color: AppColors.lightPurple),
          title: Text(
            label,
            style: TextStyle(
              color: AppColors.lightPurple,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _ConceptTile extends StatelessWidget {
  final Concept concept;
  final Strings s;
  final VoidCallback onRename;
  final VoidCallback onToggleHidden;

  const _ConceptTile({
    required this.concept,
    required this.s,
    required this.onRename,
    required this.onToggleHidden,
  });

  @override
  Widget build(BuildContext context) {
    final c = concept;
    final color =
        c.isLocked
            ? AppColors.savingsBlue
            : (c.isIncome ? AppColors.incomeGreen : AppColors.expenseRed);
    final tags = [if (c.isSystem) s.builtInTag, if (c.hidden) s.hiddenTag];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Opacity(
        opacity: c.hidden ? 0.55 : 1,
        child: Material(
          color: AppColors.cardBg,
          borderRadius: BorderRadius.circular(12),
          child: ListTile(
            leading: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                c.isLocked
                    ? Icons.savings_outlined
                    : Icons.label_outline_rounded,
                color: color,
                size: 18,
              ),
            ),
            title: Text(
              s.categoryLabel(c.name),
              style: TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle:
                tags.isEmpty && !c.isLocked
                    ? null
                    : Text(
                      c.isLocked
                          ? (c.name == kPantryCategory
                              ? s.pantryLocked
                              : s.savingsLocked)
                          : tags.join(' · '),
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
            trailing:
                c.isLocked
                    ? Icon(
                      Icons.lock_outline,
                      size: 18,
                      color: AppColors.divider,
                    )
                    : PopupMenuButton<String>(
                      color: AppColors.cardBg,
                      icon: Icon(
                        Icons.more_vert,
                        color: AppColors.textSecondary,
                      ),
                      onSelected:
                          (v) => v == 'rename' ? onRename() : onToggleHidden(),
                      itemBuilder:
                          (_) => [
                            // Los predeterminados se traducen; no se renombran.
                            if (!c.isSystem)
                              PopupMenuItem(
                                value: 'rename',
                                child: Text(
                                  s.rename,
                                  style: TextStyle(
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            PopupMenuItem(
                              value: 'hide',
                              child: Text(
                                c.hidden ? s.show : s.hide,
                                style: TextStyle(color: AppColors.textPrimary),
                              ),
                            ),
                          ],
                    ),
          ),
        ),
      ),
    );
  }
}
