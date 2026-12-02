import '../avatar/avatar_gender.dart';
import '../avatar/avatar_mood.dart';
import 'app_strings.dart';

/// Textos del personaje (vista, editor e introducción).
extension AvatarStrings on Strings {
  String _t(String es, String en) => isEn ? en : es;

  String get avatarYourCharacter => _t('Tu personaje', 'Your character');
  String get avatarEdit => _t('Editar personaje', 'Edit character');
  String get avatarHowItWent => _t('Cómo te fue', 'How it went');

  String moodLabel(AvatarMood m) => switch (m) {
    AvatarMood.quiet => _t('Tranquilo', 'Quiet'),
    AvatarMood.struggling => _t('En apuros', 'Struggling'),
    AvatarMood.tight => _t('Al límite', 'Tight'),
    AvatarMood.steady => _t('Estable', 'Steady'),
    AvatarMood.thriving => _t('Próspero', 'Thriving'),
  };

  String moodLine(AvatarMood m) => switch (m) {
    AvatarMood.quiet => _t(
      'Aún no hay ingresos ni gastos en este periodo.',
      'There is no income or spending in this period yet.',
    ),
    AvatarMood.struggling => _t(
      'Está saliendo más dinero del que entra.',
      'More money is going out than coming in.',
    ),
    AvatarMood.tight => _t(
      'Se está yendo casi todo lo que entra.',
      'Almost everything that comes in is going out.',
    ),
    AvatarMood.steady => _t(
      'Vas bien, con un margen razonable.',
      'Doing fine, with a reasonable margin.',
    ),
    AvatarMood.thriving => _t(
      '¡Excelente! Te está sobrando dinero.',
      'Great! You have money left over.',
    ),
  };

  String get avatarWhy => _t('Por qué está así', 'Why it looks like this');
  String featOpeningPositive(String v) => _t(
    'Iniciaste el periodo con un saldo a favor de $v.',
    'You started the period with $v in your favor.',
  );
  String featOpeningNegative(String v) => _t(
    'Iniciaste el periodo debiendo $v.',
    'You started the period owing $v.',
  );
  String get featMoreIncome => _t(
    'Tienes más ingresos que gastos.',
    'You have more income than expenses.',
  );
  String get featMoreExpenses => _t(
    'Tus gastos superan tus ingresos.',
    'Your expenses are higher than your income.',
  );
  String featSpentPct(int pct) => _t(
    'Usaste el $pct % de lo que entró.',
    'You used $pct% of what came in.',
  );
  String featLeft(String v) => _t(
    'Te quedan $v para el resto del periodo.',
    'You have $v left for the rest of the period.',
  );
  String featShort(String v) => _t(
    'Te faltan $v para cubrir todo.',
    'You are $v short to cover everything.',
  );
  String featCoveredByOpening(String v) => _t(
    'Lo que traías de antes cubre la diferencia ($v).',
    'What you carried over covers the difference ($v).',
  );
  String featPaidAll(int n) => _t(
    '¡Pagaste tus $n pagos del periodo!',
    'You paid all $n payments of the period!',
  );
  String featPaidSome(int paid, int total) => _t(
    'Ya pagaste $paid de $total pagos.',
    'You already paid $paid of $total payments.',
  );
  String featOverdue(int n) => _t(
    n == 1 ? 'Tienes 1 pago vencido.' : 'Tienes $n pagos vencidos.',
    n == 1 ? 'You have 1 overdue payment.' : 'You have $n overdue payments.',
  );
  String get featNoOverdue =>
      _t('No tienes pagos atrasados.', 'You have no late payments.');
  String featSaved(String v) =>
      _t('Apartaste $v para ahorro.', 'You set aside $v as savings.');
  String featToCollect(String v) =>
      _t('Aún te faltan $v por cobrar.', 'You still have $v to collect.');
  String featTop(String cat, String v) => _t(
    'Tu mayor gasto fue $cat ($v).',
    'Your biggest expense was $cat ($v).',
  );

  // Editor
  String get outfitHat => _t('Gorro', 'Hat');
  String get outfitShirt => _t('Playera', 'Shirt');
  String get outfitPants => _t('Pantalones', 'Pants');
  String get outfitShoes => _t('Calzado', 'Shoes');
  String get outfitDefault => _t('Básico', 'Basic');
  String get outfitSoon => _t('Próximamente', 'Coming soon');
  String get avatarName => _t('Nombre', 'Name');
  String get avatarGenderLabel => _t('Personaje', 'Character');
  String genderLabel(AvatarGender g) => switch (g) {
    AvatarGender.female => _t('Femenino', 'Female'),
    AvatarGender.male => _t('Masculino', 'Male'),
  };

  // Introducción
  String get onboardingMeetTitle =>
      _t('¿Cómo te llamas?', 'What is your name?');
  String get onboardingMeetBody => _t(
    'Elige tu personaje: te acompañará y reflejará cómo van tus finanzas.',
    'Pick your character: it will keep you company and reflect how your finances are going.',
  );
  String get onboardingNameHint => _t('Tu nombre', 'Your name');
  String get onboardingStart => _t('Comenzar', 'Start');
}
