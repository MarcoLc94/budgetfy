import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../avatar/avatar_controller.dart';
import '../avatar/avatar_gender.dart';
import '../avatar/avatar_mood.dart';
import '../core/app_theme.dart';
import '../core/app_strings.dart';
import '../core/avatar_strings.dart';
import '../core/period.dart';
import '../providers/finance_provider.dart';
import '../providers/settings_provider.dart';
import '../services/database_service.dart';
import '../widgets/avatar/avatar_view.dart';
import 'avatar_edit_screen.dart';

/// Personaje de cuerpo completo con su nombre, el estado que refleja cómo va
/// el periodo y un resumen breve de ese periodo.
class AvatarScreen extends StatefulWidget {
  final Period period;

  /// Cómo se llama el periodo (p. ej. "Noviembre" o "1–15 dic").
  final String title;

  const AvatarScreen({super.key, required this.period, required this.title});

  @override
  State<AvatarScreen> createState() => _AvatarScreenState();
}

Color moodColor(AvatarMood m) => switch (m) {
  AvatarMood.thriving => AppColors.mintGreen,
  AvatarMood.steady => const Color(0xFF8BC34A),
  AvatarMood.tight => Colors.orangeAccent,
  AvatarMood.struggling => AppColors.expenseRed,
  AvatarMood.quiet => AppColors.textSecondary,
};

IconData moodIcon(AvatarMood m) => switch (m) {
  AvatarMood.thriving => Icons.sentiment_very_satisfied_rounded,
  AvatarMood.steady => Icons.sentiment_satisfied_rounded,
  AvatarMood.tight => Icons.sentiment_neutral_rounded,
  AvatarMood.struggling => Icons.sentiment_very_dissatisfied_rounded,
  AvatarMood.quiet => Icons.bedtime_outlined,
};

/// Una razón del estado: suma (✓) o resta (⚠).
class Feat {
  final String text;
  final bool good;
  const Feat(this.text, this.good);
}

/// Las "hazañas" del periodo: por qué el personaje está como está.
List<Feat> featsFor(PeriodSummary sm, Strings s, NumberFormat fmt) {
  final out = <Feat>[];
  if (sm.opening > 0.004) {
    out.add(Feat(s.featOpeningPositive(fmt.format(sm.opening)), true));
  } else if (sm.opening < -0.004) {
    out.add(Feat(s.featOpeningNegative(fmt.format(-sm.opening)), false));
  }
  if (sm.income > 0 || sm.expenses > 0) {
    if (sm.balance >= 0) {
      out.add(Feat(s.featMoreIncome, true));
    } else {
      out.add(Feat(s.featMoreExpenses, false));
      if (sm.finalBalance >= 0) {
        out.add(Feat(s.featCoveredByOpening(fmt.format(-sm.balance)), true));
      }
    }
    final r = sm.spentRatio;
    if (r != null && r <= 1) {
      out.add(Feat(s.featSpentPct((r * 100).round()), r <= 0.9));
    }
    out.add(
      sm.finalBalance >= 0
          ? Feat(s.featLeft(fmt.format(sm.finalBalance)), true)
          : Feat(s.featShort(fmt.format(-sm.finalBalance)), false),
    );
  }
  if (sm.expenseCount > 0) {
    out.add(
      sm.paidCount == sm.expenseCount
          ? Feat(s.featPaidAll(sm.expenseCount), true)
          : Feat(s.featPaidSome(sm.paidCount, sm.expenseCount), true),
    );
    out.add(
      sm.overdueCount > 0
          ? Feat(s.featOverdue(sm.overdueCount), false)
          : Feat(s.featNoOverdue, true),
    );
  }
  if (sm.savings > 0.004) {
    out.add(Feat(s.featSaved(fmt.format(sm.savings)), true));
  }
  if (sm.toCollect > 0.004) {
    out.add(Feat(s.featToCollect(fmt.format(sm.toCollect)), false));
  }
  if (sm.topCategory != null) {
    out.add(
      Feat(
        s.featTop(
          s.categoryLabel(sm.topCategory!),
          fmt.format(sm.topCategoryAmount),
        ),
        true,
      ),
    );
  }
  return out;
}

class _AvatarScreenState extends State<AvatarScreen> {
  late final FinanceProvider _finance = context.read<FinanceProvider>();

  /// Lo que se traía antes del periodo (null mientras se calcula).
  double? _opening;

  @override
  void initState() {
    super.initState();
    _loadOpening();
    _finance.addListener(_loadOpening);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final gender = context.read<SettingsProvider>().avatarGender;
      context.read<AvatarController>().show(gender);
    });
  }

  @override
  void dispose() {
    _finance.removeListener(_loadOpening);
    super.dispose();
  }

  Future<void> _loadOpening() async {
    try {
      final v = await DatabaseService.balanceBefore(widget.period.start);
      if (mounted) setState(() => _opening = v);
    } catch (_) {
      if (mounted) setState(() => _opening = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final s = settings.strings;
    final finance = context.watch<FinanceProvider>();
    final controller = context.read<AvatarController>();
    final fmt = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
    final summary = PeriodSummary.of(
      finance.transactionsIn(widget.period),
      pending: finance.pendingAmount,
      opening: _opening ?? 0,
    );
    final mood = summary.mood;
    final color = moodColor(mood);
    final name =
        settings.alias.isEmpty ? s.avatarYourCharacter : settings.alias;
    final height = (MediaQuery.of(context).size.height * 0.46).clamp(
      260.0,
      440.0,
    );

    final feats = featsFor(summary, s, fmt);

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
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        actions: [
          IconButton(
            tooltip: s.avatarEdit,
            icon: Icon(Icons.edit_rounded, color: AppColors.lightPurple),
            onPressed:
                () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AvatarEditScreen()),
                ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Container(
            height: height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: RadialGradient(
                center: const Alignment(0, 0.2),
                radius: 0.9,
                colors: [
                  color.withValues(alpha: 0.28),
                  AppColors.primaryPurple.withValues(alpha: 0.18),
                  AppColors.darkBg,
                ],
              ),
            ),
            child: AvatarView(
              controller: controller,
              fullBody: true,
              placeholder: Center(
                child: Icon(
                  Icons.person_rounded,
                  size: height * 0.6,
                  color: Colors.white.withValues(alpha: 0.12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            name,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: color.withValues(alpha: 0.6)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(moodIcon(mood), color: color, size: 18),
                  const SizedBox(width: 6),
                  Text(
                    s.moodLabel(mood),
                    style: TextStyle(color: color, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            s.moodLine(mood),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
          ),
          const SizedBox(height: 16),
          if (feats.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              decoration: BoxDecoration(
                color: AppColors.cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.divider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.avatarWhy.toUpperCase(),
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final f in feats)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 1, right: 8),
                            child: Icon(
                              f.good
                                  ? Icons.check_circle_rounded
                                  : Icons.warning_amber_rounded,
                              size: 18,
                              color:
                                  f.good
                                      ? AppColors.mintGreen
                                      : Colors.orangeAccent,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              f.text,
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 14,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Abre la vista del personaje para [period].
void openAvatar(BuildContext context, Period period, String title) {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AvatarScreen(period: period, title: title),
    ),
  );
}

/// Género elegido (para pruebas sin ajustes usa el femenino).
AvatarGender currentGender(BuildContext context) {
  try {
    return context.read<SettingsProvider>().avatarGender;
  } on ProviderNotFoundException {
    return AvatarGender.female;
  }
}
