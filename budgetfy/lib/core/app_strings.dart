import '../core/period.dart';
import '../models/transaction.dart';

const _monthsFullEs = [
  'Enero',
  'Febrero',
  'Marzo',
  'Abril',
  'Mayo',
  'Junio',
  'Julio',
  'Agosto',
  'Septiembre',
  'Octubre',
  'Noviembre',
  'Diciembre',
];
const _monthsFullEn = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const _monthsShortEs = [
  'Ene',
  'Feb',
  'Mar',
  'Abr',
  'May',
  'Jun',
  'Jul',
  'Ago',
  'Sep',
  'Oct',
  'Nov',
  'Dic',
];
const _monthsShortEn = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
const _daysShortEs = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];
const _daysShortEn = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _daysFullEs = [
  'Lunes',
  'Martes',
  'Miércoles',
  'Jueves',
  'Viernes',
  'Sábado',
  'Domingo',
];
const _daysFullEn = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// Las categorías se guardan en la BD con su nombre en español (canónico);
/// aquí solo se traduce cómo se muestran.
const _categoryLabelsEn = {
  'Salario': 'Salary',
  'Freelance': 'Freelance',
  'Inversión': 'Investment',
  'Bono': 'Bonus',
  'Otro': 'Other',
  'Ahorro': 'Savings',
  'Comida': 'Food',
  'Despensa': 'Groceries',
  'Transporte': 'Transport',
  'Vivienda': 'Housing',
  'Entretenimiento': 'Entertainment',
  'Salud': 'Health',
  'Compras': 'Shopping',
  'Educación': 'Education',
  'Servicios': 'Utilities',
  'General': 'General',
  'Préstamo': 'Loan',
  'Pensión': 'Pension',
  'Venta': 'Sale',
  'Reembolso': 'Refund',
  'Regalo': 'Gift',
  'Pago de deuda': 'Debt payment',
  'Tarjeta de crédito': 'Credit card',
  'Mascotas': 'Pets',
};

class Strings {
  final bool isEn;
  const Strings(this.isEn);

  static const es = Strings(false);
  static const en = Strings(true);

  List<String> get monthsFull => isEn ? _monthsFullEn : _monthsFullEs;
  List<String> get monthsShort => isEn ? _monthsShortEn : _monthsShortEs;
  List<String> get daysShort => isEn ? _daysShortEn : _daysShortEs;
  List<String> get daysFull => isEn ? _daysFullEn : _daysFullEs;

  String categoryLabel(String category) =>
      isEn ? (_categoryLabelsEn[category] ?? category) : category;

  /// «12 de Junio 2026» / «June 12, 2026»
  String longDate(DateTime d) =>
      isEn
          ? '${monthsFull[d.month - 1]} ${d.day}, ${d.year}'
          : '${d.day} de ${monthsFull[d.month - 1]} ${d.year}';

  // ── Dashboard ──
  String get monthly => isEn ? 'Monthly' : 'Mensual';
  String get weekly => isEn ? 'Weekly' : 'Semanal';
  String get balance => isEn ? 'Balance' : 'Balance';
  String get annual => isEn ? 'Yearly' : 'Anual';
  String get income => isEn ? 'Income' : 'Ingresos';
  String get expenses => isEn ? 'Expenses' : 'Gastos';
  String get savings => isEn ? 'Savings' : 'Ahorro';
  String get incomeSingular => isEn ? 'Income' : 'Ingreso';
  String get expenseSingular => isEn ? 'Expense' : 'Egreso';
  String get expensesPlural => isEn ? 'Expenses' : 'Egresos';
  String get noData => isEn ? 'No data' : 'Sin datos';
  String get add => isEn ? 'Add' : 'Agregar';
  String get today => isEn ? 'TODAY' : 'HOY';
  String weekRangeSameMonth(int startDay, int endDay, String month) =>
      isEn ? '$month $startDay — $endDay' : '$startDay — $endDay de $month';

  // ── Day / month detail ──
  String get noMovements => isEn ? 'No movements' : 'Sin movimientos';
  String get noIncomeRegistered =>
      isEn ? 'No income registered' : 'No hay ingresos registrados';
  String get noExpensesRegistered =>
      isEn ? 'No expenses registered' : 'No hay gastos registrados';
  String get deleteAllTooltip => isEn ? 'Delete all' : 'Eliminar todos';
  String get cancelSelection =>
      isEn ? 'Cancel selection' : 'Cancelar selección';
  String get selectAll => isEn ? 'Select all' : 'Seleccionar todos';
  String get deselectAll => isEn ? 'Deselect all' : 'Deseleccionar todos';
  String get deleteSelected =>
      isEn ? 'Delete selected' : 'Eliminar seleccionados';
  String selectedCount(int n) =>
      isEn ? '$n selected' : '$n ${n == 1 ? 'seleccionado' : 'seleccionados'}';
  String get deleteMovementsTitle =>
      isEn ? 'Delete movements?' : '¿Eliminar movimientos?';
  String deleteMovementsBody(int n) =>
      isEn
          ? '$n ${n == 1 ? 'movement' : 'movements'} will be deleted. This action cannot be undone.'
          : 'Se ${n == 1 ? 'eliminará 1 movimiento' : 'eliminarán $n movimientos'}. Esta acción no se puede deshacer.';
  String get cancel => isEn ? 'Cancel' : 'Cancelar';
  String get delete => isEn ? 'Delete' : 'Eliminar';
  String get saldo => isEn ? 'Balance' : 'Saldo';
  String get noTransactions => isEn ? 'No transactions' : 'Sin transacciones';
  String get addForMonthHint =>
      isEn
          ? 'Add income or expenses for this month'
          : 'Agrega ingresos o gastos para este mes';
  String get addTransaction => isEn ? 'Add transaction' : 'Agregar transacción';

  // ── Month type detail ──
  String get total => isEn ? 'Total' : 'Total';
  String movementsInMonth(int n, String month) =>
      isEn
          ? '$n ${n == 1 ? 'movement' : 'movements'} in $month'
          : '$n ${n == 1 ? 'movimiento' : 'movimientos'} en $month';
  String get tapForDetail =>
      isEn ? 'Tap to see the detail' : 'Toca para ver el detalle';
  String nMovements(int n) => isEn ? '$n movements' : '$n movimientos';
  String noTypeThisMonth(String type) =>
      isEn
          ? 'No ${type.toLowerCase()} registered this month'
          : 'No hay ${type.toLowerCase()} registrados este mes';

  // ── Dashboard periods / views ──
  String periodTypeLabel(PeriodType t) {
    switch (t) {
      case PeriodType.daily:
        return isEn ? 'Daily' : 'Diario';
      case PeriodType.weekly:
        return isEn ? 'Weekly' : 'Semanal';
      case PeriodType.fortnight:
        return isEn ? 'Semi-monthly' : 'Quincenal';
      case PeriodType.biweekly:
        return isEn ? 'Biweekly' : 'Catorcenal';
      case PeriodType.monthly:
        return isEn ? 'Monthly' : 'Mensual';
      case PeriodType.custom:
        return isEn ? 'Custom' : 'Personalizado';
    }
  }

  String get viewLabel => isEn ? 'View' : 'Vista';
  String get listView => isEn ? 'List' : 'Lista';
  String get calendarView => isEn ? 'Calendar' : 'Calendario';
  String get pickPayday =>
      isEn ? 'Pick one of your paydays' : 'Elige uno de tus días de pago';
  String get changePayday => isEn ? 'Change payday' : 'Cambiar día de pago';

  // ── Period income/expense detail ──
  String movementsCount(int n) =>
      isEn
          ? '$n ${n == 1 ? 'movement' : 'movements'}'
          : '$n ${n == 1 ? 'movimiento' : 'movimientos'}';

  // ── Custom period ──
  String get period => isEn ? 'Period' : 'Periodo';
  String get summary => isEn ? 'Summary' : 'Resumen';
  String get customPeriod => isEn ? 'Custom period' : 'Periodo personalizado';
  String get changeDates => isEn ? 'Change dates' : 'Cambiar fechas';
  String get thisFortnight => isEn ? 'This fortnight' : 'Esta quincena';
  String get untilMonthEnd => isEn ? 'Until month end' : 'Hasta fin de mes';
  String get next15Days => isEn ? 'Next 15 days' : 'Próximos 15 días';
  String get next30Days => isEn ? 'Next 30 days' : 'Próximos 30 días';
  String get difference => isEn ? 'Difference' : 'Diferencia';
  String get includePrevBalance =>
      isEn
          ? 'Include what I carry from before'
          : 'Sumar lo que traigo de antes';
  String prevBalanceValue(String v) =>
      isEn ? 'Balance before the period: $v' : 'Saldo antes del periodo: $v';
  String youWillHave(String v) =>
      isEn ? 'You will have $v left' : 'Te quedarán $v';
  String youWillOwe(String v) =>
      isEn ? 'You will be short $v' : 'Te faltarán $v';
  String get evenBalance =>
      isEn
          ? 'Income and expenses are even'
          : 'Ingresos y gastos quedan parejos';
  String lowestPoint(String v, String date) =>
      isEn ? 'Lowest point: $v on $date' : 'Punto más bajo: $v el $date';
  String get runningBalance => isEn ? 'Running' : 'Acumulado';
  String get balanceExpected => isEn ? 'Expected' : 'Esperado';
  String get balanceReal => isEn ? 'Real' : 'Real';
  String realHave(String v) =>
      isEn ? 'You actually have $v' : 'Llevas $v a favor';
  String realOwe(String v) => isEn ? 'You are $v short so far' : 'Vas $v abajo';
  String get realEven =>
      isEn
          ? 'Paid and received are even'
          : 'Lo pagado y lo recibido van parejos';
  String expectedValue(String v) =>
      isEn ? 'Expected at the end: $v' : 'Esperado al final: $v';
  String realValue(String v) =>
      isEn ? 'Real so far: $v' : 'Real hasta ahora: $v';
  String get realHint =>
      isEn
          ? 'Only what was already received and paid'
          : 'Solo lo que ya se recibió y ya se pagó';
  String periodDays(int n) =>
      isEn ? '$n ${n == 1 ? 'day' : 'days'}' : '$n ${n == 1 ? 'día' : 'días'}';
  String get noMovementsInPeriod =>
      isEn
          ? 'No movements in this period'
          : 'No hay movimientos en este periodo';

  // ── Paid / pending ──
  String paidLabel(bool isIncome) =>
      isIncome ? (isEn ? 'Received' : 'Recibido') : (isEn ? 'Paid' : 'Pagado');
  String pendingLabel(bool isIncome) =>
      isIncome
          ? (isEn ? 'To receive' : 'Por recibir')
          : (isEn ? 'Pending' : 'Pendiente');
  String get settledLabel => isEn ? 'Settled' : 'Saldada';
  String get partlyPaidLabel => isEn ? 'Part paid' : 'Abonada';
  String payPartButton(String v) => isEn ? 'Pay $v' : 'Abonar $v';
  String willRemain(String v) =>
      isEn ? 'Still to pay afterwards: $v' : 'Quedará por pagar: $v';
  String get partPaidTitle => isEn ? 'Paid so far' : 'Abonado';
  String debtRemaining(String v) =>
      isEn ? 'Still to pay: $v' : 'Resta por pagar: $v';
  String get restPaidUnspecified =>
      isEn
          ? 'The rest stays paid without a chosen income.'
          : 'Lo demás queda pagado sin ingreso elegido.';
  String get payFromIncome =>
      isEn ? 'Pay with an income' : 'Abonar con un ingreso';
  String get partialLabel => isEn ? 'Partly used' : 'Usado parcial';
  String get chooseSource => isEn ? 'With what?' : '¿Con qué?';
  String get chooseSourceLong =>
      isEn ? 'Choose what it was paid with' : 'Elegir con qué se pagó';
  String paidSnack(String d) => isEn ? 'Paid · $d' : 'Pagado · $d';
  String get usedUpLabel => isEn ? 'Used' : 'Usado';
  String get paySourceTitle =>
      isEn ? 'What did you pay it with?' : '¿Con qué lo pagaste?';
  String get paySourceHint =>
      isEn
          ? 'Pick one or more received incomes. It does not change your balance: it records which money paid this.'
          : 'Elige uno o más ingresos ya recibidos. No cambia tu balance: solo registra qué dinero pagó esto.';
  String toCover(String v) => isEn ? 'To cover: $v' : 'Por cubrir: $v';
  String freeOf(String free, String total) =>
      isEn ? '$free free of $total' : '$free libres de $total';
  String takeAmount(String v) => isEn ? 'Takes $v' : 'Toma $v';
  String get payWithSelected => isEn ? 'Pay' : 'Pagar';
  String get paidWithoutSource =>
      isEn ? 'Mark paid without choosing' : 'Marcar pagado sin elegir';
  String get noIncomeSources =>
      isEn
          ? 'You have no received incomes with free money.'
          : 'No tienes ingresos recibidos con dinero libre.';
  String get notEnoughSources =>
      isEn
          ? 'Not enough: pick another income or mark it paid without choosing.'
          : 'No alcanza: elige otro ingreso o márcalo pagado sin elegir.';
  String get paidWithTitle => isEn ? 'Paid with' : 'Pagado con';
  String get usedForTitle => isEn ? 'Used to pay' : 'Usado para pagar';
  String remainingOfIncome(String v) => isEn ? 'Remaining: $v' : 'Restante: $v';
  String linkedOn(String v) => isEn ? 'on $v' : 'el $v';
  String get removeSource => isEn ? 'Remove source' : 'Quitar origen';
  String get unreceiveTitle =>
      isEn ? 'Mark as not received?' : '¿Marcar como no recibido?';
  String unreceiveBody(int n) =>
      isEn
          ? 'This income paid $n ${n == 1 ? 'expense' : 'expenses'}. They stay paid, but will no longer show where the money came from.'
          : 'Este ingreso pagó $n ${n == 1 ? 'gasto' : 'gastos'}. Seguirán pagados, pero ya no dirán de dónde salió el dinero.';
  String get confirm => isEn ? 'Confirm' : 'Confirmar';
  String alreadyPaidQuestion(bool isIncome) =>
      isIncome
          ? (isEn ? 'Already received' : 'Ya lo recibí')
          : (isEn ? 'Already paid' : 'Ya lo pagué');
  String get toPay => isEn ? 'To pay' : 'Por pagar';
  String get toCollect => isEn ? 'To collect' : 'Por cobrar';
  String get tapToToggle =>
      isEn ? 'Tap the status to mark it' : 'Toca el estado para marcarlo';

  // ── Recurring end / series edit ──
  String get untilLabel => isEn ? 'Until' : 'Hasta';
  String get noEnd => isEn ? 'No end' : 'Sin fin';
  String get untilDate => isEn ? 'Until a date' : 'Hasta una fecha';
  String untilShort(String date) => isEn ? 'until $date' : 'hasta $date';
  String get noEndShort => isEn ? 'no end' : 'sin fin';
  String get applyChangesTitle =>
      isEn ? 'Apply changes to…' : '¿Aplicar cambios a…?';
  String get deleteRecurringTitle =>
      isEn ? 'Delete recurring movement' : 'Eliminar movimiento recurrente';
  String get onlyThisOne => isEn ? 'Only this one' : 'Solo este';
  String get thisAndFollowing =>
      isEn ? 'This and following' : 'Este y los siguientes';
  String get recurringEditHint =>
      isEn
          ? 'This movement is part of a recurring series.'
          : 'Este movimiento es parte de una serie recurrente.';

  // ── Pay-day adjustments ──
  String get payEarly => isEn ? 'Paid in advance' : 'Pago anticipado';
  String daysBeforeLabel(int n) =>
      n == 0
          ? (isEn ? 'Same day' : 'El mismo día')
          : (isEn
              ? '$n ${n == 1 ? 'day' : 'days'} before'
              : '$n ${n == 1 ? 'día' : 'días'} antes');
  String get allowWeekendPay =>
      isEn ? 'Allow payment on weekends' : 'Permitir pago en fin de semana';
  String get weekendPayHint =>
      isEn
          ? 'If unchecked, Saturday/Sunday moves to the previous Friday'
          : 'Si no se marca, sábado o domingo se recorre al viernes anterior';
  String get weekendToFridayShort =>
      isEn ? 'weekends → Fri' : 'fin de semana → vie';

  // ── Concepts ──
  String get concepts => isEn ? 'Concepts' : 'Conceptos';
  String get searchOrCreateConcept =>
      isEn ? 'Search or create a concept' : 'Buscar o crear concepto';
  String createConceptNamed(String n) => isEn ? 'Create “$n”' : 'Crear “$n”';
  String get newConcept => isEn ? 'New concept' : 'Nuevo concepto';
  String get editConcept => isEn ? 'Edit concept' : 'Editar concepto';
  String get conceptName => isEn ? 'Name' : 'Nombre';
  String get create => isEn ? 'Create' : 'Crear';
  String get conceptExists =>
      isEn ? 'That concept already exists' : 'Ese concepto ya existe';
  String get hide => isEn ? 'Hide' : 'Ocultar';
  String get show => isEn ? 'Show' : 'Mostrar';
  String get rename => isEn ? 'Rename' : 'Renombrar';
  String get hiddenTag => isEn ? 'Hidden' : 'Oculto';
  String get builtInTag => isEn ? 'Built-in' : 'Predeterminado';
  String usedInMovements(int n) =>
      isEn
          ? 'Used in $n ${n == 1 ? 'movement' : 'movements'}'
          : 'Usado en $n ${n == 1 ? 'movimiento' : 'movimientos'}';
  String renameUpdatesHint(int n) =>
      isEn
          ? 'The $n movements that use it will be updated too.'
          : 'También se actualizarán los $n movimientos que lo usan.';
  String get hideHint =>
      isEn
          ? 'It will no longer appear when choosing a concept. Existing movements keep it.'
          : 'Ya no aparecerá al elegir concepto. Los movimientos que ya lo usan lo conservan.';
  String get savingsLocked =>
      isEn
          ? 'Savings is used to separate what you save; it cannot be changed.'
          : 'Ahorro se usa para separar lo que guardas; no se puede cambiar.';
  String get noConceptMatch =>
      isEn ? 'No concept matches' : 'Ningún concepto coincide';

  // ── Menu ──
  String get menuBudget => isEn ? 'Budget' : 'Presupuesto';
  String get configureProfile => isEn ? 'Set up profile' : 'Configurar perfil';
  String get addYourName => isEn ? 'Add your name' : 'Agrega tu nombre';
  String get modules => isEn ? 'Modules' : 'Módulos';

  /// «Recibes «Sueldo» 2 días antes · su fecha es dom 31 ene»
  String paidEarlyTag(
    bool isIncome,
    String desc,
    int days,
    String originalDate,
  ) =>
      isEn
          ? '${isIncome ? 'You receive' : 'You pay'} “$desc” '
              '$days ${days == 1 ? 'day' : 'days'} early · due $originalDate'
          : '${isIncome ? 'Recibes' : 'Pagas'} «$desc» '
              '$days ${days == 1 ? 'día' : 'días'} antes · su fecha es $originalDate';

  // ── Avatar ──
  String get avatar => isEn ? 'Avatar' : 'Avatar';
  String get avatarFemale => isEn ? 'Female' : 'Femenino';
  String get avatarMale => isEn ? 'Male' : 'Masculino';

  // ── Backup ──
  String get backup => isEn ? 'Backup' : 'Respaldo';
  String get backupHint =>
      isEn
          ? 'Your data only lives on this phone. Export a backup and keep it in Drive or send it to yourself.'
          : 'Tus datos solo viven en este teléfono. Exporta un respaldo y guárdalo en Drive o envíatelo.';
  String get exportBackup => isEn ? 'Export' : 'Exportar';
  String get importBackup => isEn ? 'Restore' : 'Restaurar';
  String get restoreTitle => isEn ? 'Restore backup?' : '¿Restaurar respaldo?';
  String get restoreBody =>
      isEn
          ? 'ALL current data on this phone will be replaced by the backup. This cannot be undone.'
          : 'TODOS los datos actuales de este teléfono se reemplazarán por los del respaldo. No se puede deshacer.';
  String get restore => isEn ? 'Restore' : 'Restaurar';
  String restoredCount(int n) =>
      isEn
          ? 'Backup restored: $n movements'
          : 'Respaldo restaurado: $n movimientos';
  String get backupError =>
      isEn ? 'Could not read the backup' : 'No se pudo leer el respaldo';

  // ── Recurring ──
  String get recurring => isEn ? 'Recurring' : 'Recurrentes';
  String get noRecurring =>
      isEn ? 'No recurring movements' : 'Sin movimientos recurrentes';
  String get recurringHint =>
      isEn
          ? 'Movements with repetition will appear here'
          : 'Los movimientos con repetición aparecerán aquí';
  String frequencyLabel(Transaction t) {
    switch (t.recurringType) {
      case RecurringType.daily:
        return isEn ? 'Daily' : 'Diario';
      case RecurringType.weekly:
        return isEn ? 'Weekly' : 'Semanal';
      case RecurringType.biweekly:
        return isEn ? 'Every 14 days' : 'Catorcenal';
      case RecurringType.fortnight:
        return isEn ? '15th & month end' : 'Quincenal (15 y fin de mes)';
      case RecurringType.monthly:
        return isEn ? 'Monthly' : 'Mensual';
      case RecurringType.custom:
        return isEn
            ? 'Every ${t.recurringIntervalDays} days'
            : 'Cada ${t.recurringIntervalDays} días';
    }
  }

  String timesCount(int n) =>
      isEn
          ? '$n ${n == 1 ? 'time' : 'times'}'
          : '$n ${n == 1 ? 'vez' : 'veces'}';
  String get deleteSeriesTitle =>
      isEn ? 'Delete recurring series?' : '¿Eliminar serie recurrente?';
  String deleteSeriesBody(String desc, int n) =>
      isEn
          ? '"$desc" will be deleted with all its payments, in every year. This action cannot be undone.'
          : 'Se eliminará "$desc" con todos sus pagos, de todos los años. Esta acción no se puede deshacer.';
  String get viewDetails => isEn ? 'View details' : 'Ver detalles';
  String get nextPayment => isEn ? 'Next payment' : 'Próximo pago';
  String inDays(int n) =>
      n == 0
          ? (isEn ? 'today' : 'hoy')
          : n == 1
          ? (isEn ? 'tomorrow' : 'mañana')
          : (isEn ? 'in $n days' : 'en $n días');
  String get upcomingPayments => isEn ? 'Upcoming payments' : 'Próximos pagos';
  String get noUpcoming => isEn ? 'No upcoming payments' : 'Sin pagos próximos';
  String get startsOn => isEn ? 'Starts' : 'Inicio';
  String get endsOn => isEn ? 'Until' : 'Hasta';
  String get frequency => isEn ? 'Frequency' : 'Frecuencia';
  String get weekendRule => isEn ? 'Weekends' : 'Fin de semana';
  String get weekendExact =>
      isEn
          ? 'Exact day, even on weekends'
          : 'El día exacto, aunque sea fin de semana';
  String get weekendFriday =>
      isEn ? 'Sat/Sun → previous Friday' : 'Sáb/dom → viernes anterior';
  String thisYearLabel(int y) => isEn ? 'In $y' : 'En $y';
  String get paymentsLabel => isEn ? 'Payments' : 'Pagos';
  String get editFromNext =>
      isEn ? 'Edit from next payment' : 'Editar desde el próximo pago';
  String get deleteSeries => isEn ? 'Delete series' : 'Eliminar serie';
  String get deleteEverything => isEn ? 'Delete all' : 'Eliminar todo';

  // ── Settings ──
  String get settings => isEn ? 'Settings' : 'Configuración';
  String get language => isEn ? 'Language' : 'Idioma';
  String get spanish => isEn ? 'Spanish' : 'Español';
  String get english => isEn ? 'English' : 'Inglés';
  String get theme => isEn ? 'Theme' : 'Tema';
  String get darkMode => isEn ? 'Dark' : 'Oscuro';
  String get lightMode => isEn ? 'Light' : 'Claro';
  String get currency => isEn ? 'Currency' : 'Moneda';

  // ── Profile ──
  String get myProfile => isEn ? 'My profile' : 'Mi perfil';
  String get aliasLabel => isEn ? 'Alias' : 'Alias';
  String get aliasHint =>
      isEn ? 'How do you want to be called?' : '¿Cómo quieres que te llamemos?';
  String get save => isEn ? 'Save' : 'Guardar';
  String get aliasSaved => isEn ? 'Alias saved' : 'Alias guardado';

  // ── Add transaction sheet ──
  String get editTransaction =>
      isEn ? 'Edit Transaction' : 'Editar Transacción';
  String get newTransaction => isEn ? 'Add Transaction' : 'Agregar Transacción';
  String get expenseToggle => isEn ? 'Expense' : 'Gasto';
  String get incomeToggle => isEn ? 'Income' : 'Ingreso';
  String get description => isEn ? 'Description' : 'Descripción';
  String get amount => isEn ? 'Amount' : 'Monto';
  String get category => isEn ? 'Category' : 'Categoría';
  String get recurrente => isEn ? 'Recurring' : 'Recurrente';
  String get custom => isEn ? 'Custom' : 'Personalizado';
  String get every => isEn ? 'Every' : 'Cada';
  String get days => isEn ? 'days' : 'días';
  String get update => isEn ? 'Update' : 'Actualizar';
  String get deleteTransaction =>
      isEn ? 'Delete transaction' : 'Eliminar transacción';
  String get deleteTransactionConfirm =>
      isEn
          ? 'Are you sure you want to delete this transaction?'
          : '¿Estás seguro de que quieres eliminar esta transacción?';
  String get fillAllFields =>
      isEn
          ? 'Fill in all fields correctly'
          : 'Completa todos los campos correctamente';
}
