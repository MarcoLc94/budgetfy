import 'app_strings.dart';
import 'period.dart';

/// Texto corto de un periodo: «16–30 nov», «28 dic – 3 ene 2027»,
/// «Noviembre 2026», «Mié 25 nov».
String periodRangeLabel(Strings s, Period p, PeriodType t) {
  final now = DateTime.now();
  String md(DateTime d) =>
      '${d.day} ${s.monthsShort[d.month - 1].toLowerCase()}';
  final yearSuffix =
      (p.start.year != now.year || p.end.year != now.year)
          ? ' ${p.end.year}'
          : '';
  switch (t) {
    case PeriodType.daily:
      return '${s.daysShort[p.start.weekday - 1]} ${md(p.start)}$yearSuffix';
    case PeriodType.monthly:
      return '${s.monthsFull[p.start.month - 1]} ${p.start.year}';
    default:
      if (p.start.month == p.end.month && p.start.year == p.end.year) {
        return '${p.start.day}–${p.end.day} '
            '${s.monthsShort[p.start.month - 1].toLowerCase()}$yearSuffix';
      }
      return '${md(p.start)} – ${md(p.end)}$yearSuffix';
  }
}
