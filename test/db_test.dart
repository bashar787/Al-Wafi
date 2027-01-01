import 'dart:io';

import 'package:al_wafi/core/accounting.dart';
import 'package:al_wafi/data/db.dart';
import 'package:al_wafi/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tmp;
  late AlWafiDb db;
  late String warehouseId;
  late String itemId;
  late String customerId;
  late String supplierId;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('alwafi_test_');
    db = AlWafiDb.openAt('${tmp.path}/test.db', '${tmp.path}/backups');
    warehouseId = db.warehouses().first.id;
    itemId = db.saveItem(
      name: 'صنف اختبار',
      barcode: '123',
      salePriceMinor: 15000,
      purchasePriceMinor: 10000,
      minQtyMilli: 2000,
    );
    customerId = db.saveParty(kind: 'customer', name: 'عميل اختبار');
    supplierId = db.saveParty(kind: 'supplier', name: 'مورد اختبار');
  });

  tearDown(() {
    db.close();
    tmp.deleteSync(recursive: true);
  });

  DocumentInput purchase({int qty = 10000, int price = 10000}) => DocumentInput(
    kind: DocKind.purchase,
    date: todayIso(),
    partyId: supplierId,
    warehouseId: warehouseId,
    onCredit: true,
    lines: [DocLineInput(itemId: itemId, qtyMilli: qty, unitPriceMinor: price)],
  );

  test('purchase then sale posts balanced journals and stock', () {
    final purId = db.saveDocument(purchase());
    db.postDocument(purId);
    expect(db.stockOf(itemId, warehouseId).qtyMilli, 10000);
    expect(db.accountBalance(Acc.inventory), 100000);
    expect(db.accountBalance(Acc.payables), -100000);

    final saleId = db.saveDocument(
      DocumentInput(
        kind: DocKind.sale,
        date: todayIso(),
        partyId: customerId,
        warehouseId: warehouseId,
        onCredit: true,
        lines: [
          DocLineInput(itemId: itemId, qtyMilli: 4000, unitPriceMinor: 15000),
        ],
      ),
    );
    db.postDocument(saleId);
    expect(db.stockOf(itemId, warehouseId).qtyMilli, 6000);
    expect(db.accountBalance(Acc.receivables), 60000);
    expect(db.accountBalance(Acc.salesRevenue), -60000);
    expect(db.accountBalance(Acc.cogs), 40000);
    expect(db.accountBalance(Acc.inventory), 60000);
    // Trial balance: total debit balances equal total credit balances.
    final tb = db.trialBalance(from: '2000-01-01', to: '2100-01-01');
    final sum = tb.fold(0, (s, r) => s + r.balanceMinor);
    expect(sum, 0);
  });

  test('double posting is prevented', () {
    final id = db.saveDocument(purchase());
    db.postDocument(id);
    expect(() => db.postDocument(id), throwsStateError);
  });

  test('negative stock is prevented by default', () {
    final id = db.saveDocument(
      DocumentInput(
        kind: DocKind.sale,
        date: todayIso(),
        partyId: customerId,
        warehouseId: warehouseId,
        onCredit: true,
        lines: [
          DocLineInput(itemId: itemId, qtyMilli: 1000, unitPriceMinor: 15000),
        ],
      ),
    );
    expect(() => db.postDocument(id), throwsStateError);
    expect(db.documentById(id)!.status, 'draft');
  });

  test('reversal restores stock and balances, cannot reverse twice', () {
    final purId = db.saveDocument(purchase());
    db.postDocument(purId);
    final saleId = db.saveDocument(
      DocumentInput(
        kind: DocKind.sale,
        date: todayIso(),
        warehouseId: warehouseId,
        lines: [
          DocLineInput(itemId: itemId, qtyMilli: 3000, unitPriceMinor: 15000),
        ],
      ),
    );
    db.postDocument(saleId);
    expect(db.accountBalance(Acc.cash), 45000);
    db.reverseDocument(saleId);
    expect(db.stockOf(itemId, warehouseId).qtyMilli, 10000);
    expect(db.accountBalance(Acc.cash), 0);
    expect(db.accountBalance(Acc.salesRevenue), 0);
    expect(() => db.reverseDocument(saleId), throwsStateError);
  });

  test('partial payment splits cash and receivable', () {
    final purId = db.saveDocument(purchase());
    db.postDocument(purId);
    final saleId = db.saveDocument(
      DocumentInput(
        kind: DocKind.sale,
        date: todayIso(),
        partyId: customerId,
        warehouseId: warehouseId,
        paidMinor: 20000,
        lines: [
          DocLineInput(itemId: itemId, qtyMilli: 4000, unitPriceMinor: 15000),
        ],
      ),
    );
    db.postDocument(saleId);
    expect(db.accountBalance(Acc.cash), 20000);
    expect(db.accountBalance(Acc.receivables), 40000);
  });

  test('cash payment voucher blocked when balance insufficient', () {
    expect(
      () => db.addVoucher(
        kind: 'payment',
        date: todayIso(),
        amountMinor: 5000,
        otherAccountCode: Acc.operatingExpense,
      ),
      throwsStateError,
    );
  });

  test('backup export and import round trip', () {
    final purId = db.saveDocument(purchase());
    db.postDocument(purId);
    final backup = db.exportBackup();
    expect(File(backup).existsSync(), isTrue);
    // Mutate after backup, then restore.
    db.saveParty(kind: 'customer', name: 'عميل بعد النسخة');
    expect(db.parties(search: 'بعد النسخة'), isNotEmpty);
    db.importBackup(backup);
    expect(db.parties(search: 'بعد النسخة'), isEmpty);
    expect(db.stockOf(itemId, warehouseId).qtyMilli, 10000);
  });

  test('purchase charges and bonus capitalise into cost', () {
    final id = db.saveDocument(
      DocumentInput(
        kind: DocKind.purchase,
        date: '2027-01-01',
        partyId: supplierId,
        warehouseId: warehouseId,
        onCredit: true,
        extraChargesMinor: 20000, // 200 charges on 1000 goods
        lines: [
          DocLineInput(
            itemId: itemId,
            qtyMilli: 10000,
            unitPriceMinor: 10000,
            bonusQtyMilli: 2000,
          ),
        ],
      ),
    );
    db.postDocument(id);
    final stock = db.stockOf(itemId, warehouseId);
    expect(stock.qtyMilli, 12000); // 10 + 2 bonus
    expect(stock.avgCostMinor, 10000); // 1200 / 12 = 100
    expect(db.accountBalance(Acc.inventory), 120000);
    expect(db.accountBalance(Acc.payables), -120000);
  });

  test('item units convert quantity and price', () {
    db.saveItemUnit(
      itemId: itemId,
      unitName: 'كرتون',
      factorMilli: 12000,
      salePriceMinor: 180000,
      barcode: 'CARTON1',
    );
    expect(db.itemUnits(itemId).single.factorMilli, 12000);
    final purId = db.saveDocument(purchase());
    db.postDocument(purId); // 10 base @100
    final saleId = db.saveDocument(
      DocumentInput(
        kind: DocKind.sale,
        date: '2027-01-02',
        partyId: customerId,
        warehouseId: warehouseId,
        lines: [
          DocLineInput(
            itemId: itemId,
            qtyMilli: 500,
            unitPriceMinor: 180000,
            unitName: 'كرتون',
            unitFactorMilli: 12000,
          ),
        ],
      ),
    );
    // half carton = 6 base units, total 900
    expect(db.documentById(saleId)!.totalMinor, 90000);
    db.postDocument(saleId);
    expect(db.stockOf(itemId, warehouseId).qtyMilli, 4000);
  });

  test('quotation converts to sale draft; search filters work', () {
    final qId = db.saveDocument(
      DocumentInput(
        kind: DocKind.quotation,
        date: '2027-01-03',
        partyId: customerId,
        warehouseId: warehouseId,
        lines: [
          DocLineInput(itemId: itemId, qtyMilli: 1000, unitPriceMinor: 15000),
        ],
      ),
    );
    db.postDocument(qId);
    expect(db.stockOf(itemId, warehouseId).qtyMilli, 0);
    final saleId = db.convertQuotationToSale(qId);
    final sale = db.documentById(saleId)!;
    expect(sale.kind, DocKind.sale);
    expect(sale.status, 'draft');
    expect(
      db.searchDocuments(status: 'draft').map((d) => d.id),
      contains(saleId),
    );
    expect(db.searchDocuments(fromDate: '2027-01-04'), isEmpty);
  });

  test('multi-line manual journal balances', () {
    db.addJournalLines(
      date: '2027-01-01',
      memo: 'قيد متعدد',
      lines: [
        JournalLineDraft(accountCode: Acc.operatingExpense, debitMinor: 30000),
        JournalLineDraft(accountCode: Acc.operatingExpense, debitMinor: 20000),
        JournalLineDraft(accountCode: Acc.cash, creditMinor: 50000),
      ],
    );
    expect(db.accountBalance(Acc.operatingExpense), 50000);
    expect(db.accountBalance(Acc.cash), -50000);
  });
}
