import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../avatar/avatar_gender.dart';
import '../core/app_strings.dart';
import '../core/period.dart';
import '../core/app_theme.dart';

class SettingsProvider extends ChangeNotifier {
  static const _kAlias = 'alias';
  static const _kLanguage = 'language';
  static const _kIsDark = 'is_dark';
  static const _kCurrency = 'currency';
  static const _kDashPeriod = 'dash_period';
  static const _kDashCalendar = 'dash_calendar';
  static const _kBiweeklyAnchor = 'biweekly_anchor';
  // Mismas claves que usaba la pantalla de Periodo, para conservar el rango.
  static const _kCustomStart = 'period_start';
  static const _kCustomEnd = 'period_end';
  static const _kPeriodCarry = 'period_carry';
  static const _kPeriodReal = 'period_real';
  static const _kAvatarGender = 'avatar_gender';

  SharedPreferences? _prefs;

  String _alias = '';
  String _language = 'es';
  bool _isDark = true;
  String _currency = 'MXN';
  PeriodType _dashPeriod = PeriodType.weekly;
  bool _dashCalendar = true;
  DateTime? _biweeklyAnchor;
  Period? _customRange;
  bool _periodCarry = false;
  bool _periodReal = false;
  AvatarGender _avatarGender = AvatarGender.female;

  String get alias => _alias;
  String get language => _language;
  bool get isDark => _isDark;
  String get currency => _currency;
  PeriodType get dashPeriod => _dashPeriod;
  bool get dashCalendar => _dashCalendar;
  DateTime? get biweeklyAnchor => _biweeklyAnchor;
  Period? get customRange => _customRange;
  bool get periodCarry => _periodCarry;

  /// Balance del periodo: real (solo lo pagado/recibido) o esperado (todo).
  bool get periodReal => _periodReal;
  AvatarGender get avatarGender => _avatarGender;

  PeriodConfig get periodConfig => PeriodConfig(
    _dashPeriod,
    biweeklyAnchor: _biweeklyAnchor,
    custom: _customRange,
  );

  Strings get strings => _language == 'en' ? Strings.en : Strings.es;

  /// Inicial para el avatar; «?» si aún no hay alias.
  String get aliasInitial =>
      _alias.isEmpty ? '?' : _alias.characters.first.toUpperCase();

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    _alias = _prefs!.getString(_kAlias) ?? '';
    _language = _prefs!.getString(_kLanguage) ?? 'es';
    _isDark = _prefs!.getBool(_kIsDark) ?? true;
    _currency = _prefs!.getString(_kCurrency) ?? 'MXN';
    _dashPeriod = PeriodType.values.firstWhere(
      (e) => e.name == _prefs!.getString(_kDashPeriod),
      orElse: () => PeriodType.weekly,
    );
    _dashCalendar = _prefs!.getBool(_kDashCalendar) ?? true;
    _biweeklyAnchor = DateTime.tryParse(
      _prefs!.getString(_kBiweeklyAnchor) ?? '',
    );
    final cs = DateTime.tryParse(_prefs!.getString(_kCustomStart) ?? '');
    final ce = DateTime.tryParse(_prefs!.getString(_kCustomEnd) ?? '');
    _customRange =
        (cs != null && ce != null && !ce.isBefore(cs)) ? Period(cs, ce) : null;
    _periodCarry = _prefs!.getBool(_kPeriodCarry) ?? false;
    _periodReal = _prefs!.getBool(_kPeriodReal) ?? false;
    _avatarGender = AvatarGender.values.firstWhere(
      (g) => g.name == _prefs!.getString(_kAvatarGender),
      orElse: () => AvatarGender.female,
    );
    AppColors.setDark(_isDark);
  }

  Future<void> setAlias(String value) async {
    _alias = value.trim().replaceAll('@', '');
    await _prefs?.setString(_kAlias, _alias);
    notifyListeners();
  }

  Future<void> setLanguage(String value) async {
    _language = value;
    await _prefs?.setString(_kLanguage, value);
    notifyListeners();
  }

  Future<void> setDark(bool value) async {
    _isDark = value;
    AppColors.setDark(value);
    await _prefs?.setBool(_kIsDark, value);
    notifyListeners();
  }

  Future<void> setCurrency(String value) async {
    _currency = value;
    await _prefs?.setString(_kCurrency, value);
    notifyListeners();
  }

  Future<void> setDashPeriod(PeriodType value) async {
    _dashPeriod = value;
    await _prefs?.setString(_kDashPeriod, value.name);
    notifyListeners();
  }

  Future<void> setDashCalendar(bool value) async {
    _dashCalendar = value;
    await _prefs?.setBool(_kDashCalendar, value);
    notifyListeners();
  }

  Future<void> setBiweeklyAnchor(DateTime value) async {
    _biweeklyAnchor = dayOf(value);
    await _prefs?.setString(
      _kBiweeklyAnchor,
      _biweeklyAnchor!.toIso8601String(),
    );
    notifyListeners();
  }

  Future<void> setCustomRange(Period value) async {
    _customRange = value;
    await _prefs?.setString(_kCustomStart, value.start.toIso8601String());
    await _prefs?.setString(_kCustomEnd, value.end.toIso8601String());
    notifyListeners();
  }

  Future<void> setAvatarGender(AvatarGender value) async {
    _avatarGender = value;
    await _prefs?.setString(_kAvatarGender, value.name);
    notifyListeners();
  }

  Future<void> setPeriodReal(bool value) async {
    _periodReal = value;
    await _prefs?.setBool(_kPeriodReal, value);
    notifyListeners();
  }

  Future<void> setPeriodCarry(bool value) async {
    _periodCarry = value;
    await _prefs?.setBool(_kPeriodCarry, value);
    notifyListeners();
  }
}
