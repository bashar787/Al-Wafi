import 'package:al_wafi/core/accounting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('money parsing and formatting', () {
    test('parses grouped decimals to minor units', () {
      expect(parseMoneyToMinor('1,250.50'), 125050);
      expect(parseMoneyToMinor('100'), 10000);
      expect(parseMoneyToMinor('0.1'), 10);
      expect(parseMoneyToMinor('abc'), isNull);
    });

    test('parses Arabic-Indic digits', () {
      expect(parseMoneyToMinor('١٢٣.٥'), 12350);
    });

    test('formats minor units with grouping', () {
      expect(formatMinor(125050), '1,250.50');
      expect(formatMinor(10000), '100');
      expect(formatMinor(-500), '-5');
    });

    test('quantity milli parsing and formatting', () {
      expect(parseQtyToMilli('2.5'), 2500);
      expect(formatQtyMilli(2500), '2.5');
      expect(formatQtyMilli(3000), '3');
    });
  });

  group('currency conversion', () {
    test('converts foreign to base at scaled rate', () {
      // 10.00 USD at 530 YER/USD = 5300.00 YER
      expect(convertMinor(1000, 530 * rateScale), 530000);
    });

    test('converts back and rounds half away from zero', () {
      expect(convertMinorBack(530000, 530 * rateScale), 1000);
      expect(convertMinor(1, rateScale ~/ 2), 1); // 0.5 rounds to 1
      expect(convertMinor(-1, rateScale ~/ 2), -1);
    });

    test('rejects non-positive rate', () {
      expect(() => convertMinor(100, 0), throwsArgumentError);
    });
  });

  group('weighted average cost', () {
    test('blends old and new stock', () {
      // 10 units @ 100 + 10 units @ 200 => avg 150
      expect(
        weightedAverageCost(
          oldQtyMilli: 10000,
          oldAvgCostMinor: 10000,
          inQtyMilli: 10000,
          inUnitCostMinor: 20000,
        ),
        15000,
      );
    });

    test('first receipt sets the average', () {
      expect(
        weightedAverageCost(
          oldQtyMilli: 0,
          oldAvgCostMinor: 0,
          inQtyMilli: 5000,
          inUnitCostMinor: 12345,
        ),
        12345,
      );
    });
  });

  group('document journals balance', () {
    void expectBalanced(List<JournalLineDraft> lines) {
      expect(
        journalBalanced(lines),
        isTrue,
        reason: 'debit must equal credit and be positive',
      );
    }

    test('cash sale with discount, tax and cost', () {
      final lines = buildDocumentJournal(
        kind: DocKind.sale,
        grossMinor: 100000,
        discountMinor: 10000,
        taxMinor: 4500,
        costMinor: 60000,
        onCredit: false,
        cashAccountCode: Acc.cash,
      );
      expectBalanced(lines);
      final cash = lines.firstWhere((l) => l.accountCode == Acc.cash);
      expect(cash.debitMinor, 94500);
    });

    test('credit sale debits receivables with party', () {
      final lines = buildDocumentJournal(
        kind: DocKind.sale,
        grossMinor: 50000,
        discountMinor: 0,
        taxMinor: 0,
        costMinor: 30000,
        onCredit: true,
        cashAccountCode: Acc.cash,
        partyId: 'p1',
      );
      expectBalanced(lines);
      final rec = lines.firstWhere((l) => l.accountCode == Acc.receivables);
      expect(rec.debitMinor, 50000);
      expect(rec.partyId, 'p1');
    });

    test('credit purchase credits payables, inventory at net', () {
      final lines = buildDocumentJournal(
        kind: DocKind.purchase,
        grossMinor: 80000,
        discountMinor: 8000,
        taxMinor: 3600,
        costMinor: 72000,
        onCredit: true,
        cashAccountCode: Acc.bank,
        partyId: 's1',
      );
      expectBalanced(lines);
      final inv = lines.firstWhere((l) => l.accountCode == Acc.inventory);
      expect(inv.debitMinor, 72000);
      final pay = lines.firstWhere((l) => l.accountCode == Acc.payables);
      expect(pay.creditMinor, 75600);
    });

    test('sale return reverses revenue and restores inventory', () {
      final lines = buildDocumentJournal(
        kind: DocKind.saleReturn,
        grossMinor: 20000,
        discountMinor: 0,
        taxMinor: 1000,
        costMinor: 12000,
        onCredit: false,
        cashAccountCode: Acc.cash,
      );
      expectBalanced(lines);
    });

    test('purchase return reverses inventory and payable', () {
      final lines = buildDocumentJournal(
        kind: DocKind.purchaseReturn,
        grossMinor: 20000,
        discountMinor: 2000,
        taxMinor: 900,
        costMinor: 18000,
        onCredit: true,
        cashAccountCode: Acc.cash,
        partyId: 's1',
      );
      expectBalanced(lines);
    });

    test('quotation and purchase order produce no journal', () {
      expect(
        buildDocumentJournal(
          kind: DocKind.quotation,
          grossMinor: 1000,
          discountMinor: 0,
          taxMinor: 0,
          costMinor: 0,
          onCredit: false,
          cashAccountCode: Acc.cash,
        ),
        isEmpty,
      );
    });

    test('receipt and payment vouchers balance', () {
      expectBalanced(
        buildReceiptJournal(
          amountMinor: 25000,
          cashAccountCode: Acc.cash,
          creditAccountCode: Acc.receivables,
          partyId: 'p1',
        ),
      );
      expectBalanced(
        buildPaymentJournal(
          amountMinor: 25000,
          cashAccountCode: Acc.bank,
          debitAccountCode: Acc.payables,
          partyId: 's1',
        ),
      );
    });

    test('reversed lines swap debit and credit and stay balanced', () {
      final lines = buildDocumentJournal(
        kind: DocKind.sale,
        grossMinor: 10000,
        discountMinor: 0,
        taxMinor: 0,
        costMinor: 4000,
        onCredit: false,
        cashAccountCode: Acc.cash,
      );
      final reversed = lines.map((l) => l.reversed()).toList();
      expectBalanced(reversed);
      final cash = reversed.firstWhere((l) => l.accountCode == Acc.cash);
      expect(cash.creditMinor, 10000);
      expect(cash.debitMinor, 0);
    });
  });

  group('document totals', () {
    test('line total, discount, tax and grand total', () {
      // 2.5 units at 40.00 = 100.00; discount 10; tax 5% of 90 = 4.50
      expect(lineTotalMinor(2500, 4000), 10000);
      expect(percentOfMinor(9000, 500), 450);
    });
  });
}
