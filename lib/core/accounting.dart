/// Pure accounting core for Al-Wafi.
///
/// Money is always integer minor units (100 minor = 1 major).
/// Quantities are integer milli-units (1000 = 1 unit).
/// Exchange rates are scaled by [rateScale]: base-currency major units
/// per one foreign major unit, multiplied by 1,000,000.
/// No floating point is used anywhere in accounting math.
library;

const int rateScale = 1000000;
const int qtyScale = 1000;
const int minorPerMajor = 100;

/// Rounds numerator/denominator half away from zero using integers only.
int divRound(int numerator, int denominator) {
  if (denominator == 0) throw ArgumentError('division by zero');
  final sign = (numerator < 0) != (denominator < 0) ? -1 : 1;
  final n = numerator.abs();
  final d = denominator.abs();
  return sign * ((n * 2 + d) ~/ (2 * d));
}

/// Converts an amount in foreign minor units to base minor units.
int convertMinor(int foreignMinor, int rateScaled) {
  if (rateScaled <= 0) throw ArgumentError('exchange rate must be positive');
  return divRound(foreignMinor * rateScaled, rateScale);
}

/// Inverse conversion: base minor units to foreign minor units.
int convertMinorBack(int baseMinor, int rateScaled) {
  if (rateScaled <= 0) throw ArgumentError('exchange rate must be positive');
  return divRound(baseMinor * rateScale, rateScaled);
}

/// Line total for [qtyMilli] units at [unitPriceMinor] per unit.
int lineTotalMinor(int qtyMilli, int unitPriceMinor) =>
    divRound(qtyMilli * unitPriceMinor, qtyScale);

/// [bps] basis points (100 bps = 1%) of [amountMinor].
int percentOfMinor(int amountMinor, int bps) =>
    divRound(amountMinor * bps, 10000);

/// New weighted-average unit cost (minor per unit) after receiving stock.
int weightedAverageCost({
  required int oldQtyMilli,
  required int oldAvgCostMinor,
  required int inQtyMilli,
  required int inUnitCostMinor,
}) {
  if (inQtyMilli <= 0) return oldAvgCostMinor;
  if (oldQtyMilli <= 0) return inUnitCostMinor;
  final oldValue = oldQtyMilli * oldAvgCostMinor;
  final inValue = inQtyMilli * inUnitCostMinor;
  return divRound(oldValue + inValue, oldQtyMilli + inQtyMilli);
}

/// Parses a user-typed major amount like "1,250.50" or Arabic-Indic digits
/// into integer minor units. Returns null when invalid.
int? parseMoneyToMinor(String input) {
  final v = parseDecimalScaled(input, minorPerMajor);
  return v;
}

/// Parses a quantity like "2.5" into milli-units.
int? parseQtyToMilli(String input) => parseDecimalScaled(input, qtyScale);

/// Parses an exchange rate like "530.25" into scaled integer.
int? parseRateScaled(String input) => parseDecimalScaled(input, rateScale);

/// Parses a percent like "5" or "2.5" into basis points.
int? parsePercentToBps(String input) => parseDecimalScaled(input, 100);

int? parseDecimalScaled(String input, int scale) {
  var s = input.trim();
  if (s.isEmpty) return null;
  // Arabic-Indic and Eastern Arabic digits to ASCII.
  s = s.replaceAllMapped(RegExp(r'[٠-٩۰-۹]'), (m) {
    final c = m.group(0)!.codeUnitAt(0);
    final d = c >= 0x6F0 ? c - 0x6F0 : c - 0x660;
    return '$d';
  });
  s = s.replaceAll('٬', '').replaceAll(',', '').replaceAll(' ', '');
  s = s.replaceAll('٫', '.');
  var negative = false;
  if (s.startsWith('-')) {
    negative = true;
    s = s.substring(1);
  }
  if (s.isEmpty) return null;
  final parts = s.split('.');
  if (parts.length > 2) return null;
  final whole = parts[0].isEmpty ? '0' : parts[0];
  if (!RegExp(r'^\d+$').hasMatch(whole)) return null;
  var frac = parts.length == 2 ? parts[1] : '';
  if (frac.isNotEmpty && !RegExp(r'^\d+$').hasMatch(frac)) return null;
  final scaleDigits = scale.toString().length - 1;
  var result = int.parse(whole) * scale;
  if (frac.isNotEmpty) {
    if (frac.length > scaleDigits) {
      // Round half up on the first discarded digit.
      final keep = frac.substring(0, scaleDigits);
      final rest = frac.substring(scaleDigits);
      var fracValue = keep.isEmpty ? 0 : int.parse(keep);
      if (int.parse(rest[0]) >= 5) fracValue += 1;
      result += fracValue;
    } else {
      result += int.parse(frac.padRight(scaleDigits, '0'));
    }
  }
  return negative ? -result : result;
}

/// Formats minor units as grouped major amount, trimming trailing zeros.
String formatMinor(int minor, {bool showZeroDecimals = false}) {
  final sign = minor < 0 ? '-' : '';
  final abs = minor.abs();
  final whole = abs ~/ minorPerMajor;
  final frac = abs % minorPerMajor;
  final grouped = _groupThousands(whole);
  if (frac == 0 && !showZeroDecimals) return '$sign$grouped';
  final fracStr = frac.toString().padLeft(2, '0');
  return '$sign$grouped.$fracStr';
}

String formatQtyMilli(int qtyMilli) {
  final sign = qtyMilli < 0 ? '-' : '';
  final abs = qtyMilli.abs();
  final whole = abs ~/ qtyScale;
  final frac = abs % qtyScale;
  if (frac == 0) return '$sign${_groupThousands(whole)}';
  var fracStr = frac.toString().padLeft(3, '0');
  fracStr = fracStr.replaceAll(RegExp(r'0+$'), '');
  return '$sign${_groupThousands(whole)}.$fracStr';
}

String formatRateScaled(int rateScaled) {
  if (rateScaled == rateScale) return '1';
  final whole = rateScaled ~/ rateScale;
  final frac = rateScaled % rateScale;
  if (frac == 0) return _groupThousands(whole);
  var fracStr = frac.toString().padLeft(6, '0');
  fracStr = fracStr.replaceAll(RegExp(r'0+$'), '');
  return '${_groupThousands(whole)}.$fracStr';
}

String _groupThousands(int value) {
  final s = value.toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}

enum DocKind {
  sale,
  purchase,
  saleReturn,
  purchaseReturn,
  quotation,
  purchaseOrder,
}

extension DocKindX on DocKind {
  String get code => switch (this) {
    DocKind.sale => 'sale',
    DocKind.purchase => 'purchase',
    DocKind.saleReturn => 'sale_return',
    DocKind.purchaseReturn => 'purchase_return',
    DocKind.quotation => 'quotation',
    DocKind.purchaseOrder => 'purchase_order',
  };

  String get labelAr => switch (this) {
    DocKind.sale => 'فاتورة مبيعات',
    DocKind.purchase => 'فاتورة مشتريات',
    DocKind.saleReturn => 'مردود مبيعات',
    DocKind.purchaseReturn => 'مردود مشتريات',
    DocKind.quotation => 'عرض سعر',
    DocKind.purchaseOrder => 'طلب شراء',
  };

  String get prefix => switch (this) {
    DocKind.sale => 'SAL',
    DocKind.purchase => 'PUR',
    DocKind.saleReturn => 'SRT',
    DocKind.purchaseReturn => 'PRT',
    DocKind.quotation => 'QUO',
    DocKind.purchaseOrder => 'PO',
  };

  bool get affectsStock =>
      this == DocKind.sale ||
      this == DocKind.purchase ||
      this == DocKind.saleReturn ||
      this == DocKind.purchaseReturn;

  /// +1 stock in, -1 stock out, 0 none.
  int get stockDirection => switch (this) {
    DocKind.purchase || DocKind.saleReturn => 1,
    DocKind.sale || DocKind.purchaseReturn => -1,
    _ => 0,
  };

  bool get isSalesSide =>
      this == DocKind.sale ||
      this == DocKind.saleReturn ||
      this == DocKind.quotation;

  static DocKind fromCode(String code) => DocKind.values.firstWhere(
    (k) => k.code == code,
    orElse: () => DocKind.sale,
  );
}

/// Well-known account codes seeded in the chart of accounts.
abstract final class Acc {
  static const cash = '1100';
  static const bank = '1110';
  static const receivables = '1200';
  static const inventory = '1300';
  static const taxInput = '1400';
  static const payables = '2100';
  static const taxPayable = '2200';
  static const capital = '3100';
  static const openingEquity = '3200';
  static const salesRevenue = '4100';
  static const salesDiscount = '4300';
  static const purchaseDiscount = '4400';
  static const cogs = '5100';
  static const operatingExpense = '5200';
}

class JournalLineDraft {
  const JournalLineDraft({
    required this.accountCode,
    this.debitMinor = 0,
    this.creditMinor = 0,
    this.partyId,
    this.memo = '',
  });

  final String accountCode;
  final int debitMinor;
  final int creditMinor;
  final String? partyId;
  final String memo;

  JournalLineDraft reversed() => JournalLineDraft(
    accountCode: accountCode,
    debitMinor: creditMinor,
    creditMinor: debitMinor,
    partyId: partyId,
    memo: memo,
  );
}

bool journalBalanced(List<JournalLineDraft> lines) {
  var debit = 0;
  var credit = 0;
  for (final l in lines) {
    debit += l.debitMinor;
    credit += l.creditMinor;
  }
  return debit == credit && debit > 0;
}

/// Builds the balanced double-entry journal for a trade document.
/// All amounts are base-currency minor units.
/// [grossMinor] lines total before discount, [discountMinor],
/// [taxMinor], [costMinor] total inventory cost of the lines.
/// [cashAccountCode] is cash or bank; when [onCredit] the party account
/// (receivables/payables) is used instead.
List<JournalLineDraft> buildDocumentJournal({
  required DocKind kind,
  required int grossMinor,
  required int discountMinor,
  required int taxMinor,
  required int costMinor,
  required bool onCredit,
  required String cashAccountCode,
  String? partyId,
  int? paidMinor,
  int extraChargesMinor = 0,
}) {
  final net = grossMinor - discountMinor;
  final total = net + taxMinor;
  final lines = <JournalLineDraft>[];
  void add(String code, int debit, int credit, {bool party = false}) {
    if (debit == 0 && credit == 0) return;
    lines.add(
      JournalLineDraft(
        accountCode: code,
        debitMinor: debit,
        creditMinor: credit,
        partyId: party ? partyId : null,
      ),
    );
  }

  // Partial payment: paid part to cash/bank, remainder to party account.
  final payableTotal = kind == DocKind.purchase
      ? total + extraChargesMinor
      : total;
  final paid = paidMinor ?? (onCredit ? 0 : payableTotal);
  final remainder = payableTotal - paid;
  switch (kind) {
    case DocKind.sale:
      add(cashAccountCode, paid, 0);
      add(Acc.receivables, remainder, 0, party: true);
      add(Acc.salesDiscount, discountMinor, 0);
      add(Acc.salesRevenue, 0, grossMinor);
      add(Acc.taxPayable, 0, taxMinor);
      add(Acc.cogs, costMinor, 0);
      add(Acc.inventory, 0, costMinor);
    case DocKind.saleReturn:
      add(Acc.salesRevenue, grossMinor, 0);
      add(Acc.taxPayable, taxMinor, 0);
      add(Acc.salesDiscount, 0, discountMinor);
      add(cashAccountCode, 0, paid);
      add(Acc.receivables, 0, remainder, party: true);
      add(Acc.inventory, costMinor, 0);
      add(Acc.cogs, 0, costMinor);
    case DocKind.purchase:
      // Extra charges (freight etc.) capitalise into inventory cost;
      // the payable/cash side grows by the same amount via paid/remainder
      // computed by the caller against total+charges. Here we add the
      // charge to inventory and to the credit side explicitly.
      add(Acc.inventory, net + extraChargesMinor, 0);
      add(Acc.taxInput, taxMinor, 0);
      add(cashAccountCode, 0, paid);
      add(Acc.payables, 0, remainder, party: true);
    case DocKind.purchaseReturn:
      add(cashAccountCode, paid, 0);
      add(Acc.payables, remainder, 0, party: true);
      add(Acc.inventory, 0, net);
      add(Acc.taxInput, 0, taxMinor);
    case DocKind.quotation:
    case DocKind.purchaseOrder:
      return const [];
  }
  return lines;
}

/// Receipt voucher: money in from a party (or other income account).
List<JournalLineDraft> buildReceiptJournal({
  required int amountMinor,
  required String cashAccountCode,
  required String creditAccountCode,
  String? partyId,
}) {
  return [
    JournalLineDraft(accountCode: cashAccountCode, debitMinor: amountMinor),
    JournalLineDraft(
      accountCode: creditAccountCode,
      creditMinor: amountMinor,
      partyId: creditAccountCode == Acc.receivables ? partyId : null,
    ),
  ];
}

/// Payment voucher: money out to a party (or an expense account).
List<JournalLineDraft> buildPaymentJournal({
  required int amountMinor,
  required String cashAccountCode,
  required String debitAccountCode,
  String? partyId,
}) {
  return [
    JournalLineDraft(
      accountCode: debitAccountCode,
      debitMinor: amountMinor,
      partyId: debitAccountCode == Acc.payables ? partyId : null,
    ),
    JournalLineDraft(accountCode: cashAccountCode, creditMinor: amountMinor),
  ];
}
