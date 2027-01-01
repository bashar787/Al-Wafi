import '../core/accounting.dart';

class CurrencyInfo {
  const CurrencyInfo({
    required this.code,
    required this.nameAr,
    required this.symbol,
    required this.rateScaled,
    required this.isBase,
  });
  final String code;
  final String nameAr;
  final String symbol;
  final int rateScaled;
  final bool isBase;
}

class AccountInfo {
  const AccountInfo({
    required this.id,
    required this.code,
    required this.nameAr,
    required this.type,
    required this.parentCode,
    required this.isGroup,
    this.balanceMinor = 0,
    this.manualNo = '',
    this.rank = 0,
    this.level = 1,
    this.pricingLevel = '',
    this.linkedType = '',
    this.branchName = '',
    this.groupName = '',
    this.phone = '',
    this.address = '',
    this.minBalanceMinor = 0,
    this.maxBalanceMinor = 0,
    this.notes = '',
    this.isStopped = false,
    this.showInFinancial = true,
  });
  final String id;
  final String code;
  final String nameAr;
  final String type; // asset liability equity revenue expense
  final String parentCode;
  final bool isGroup;
  final int balanceMinor; // debit - credit
  final String manualNo;
  final int rank;
  final int level;
  final String pricingLevel;
  final String linkedType;
  final String branchName;
  final String groupName;
  final String phone;
  final String address;
  final int minBalanceMinor;
  final int maxBalanceMinor;
  final String notes;
  final bool isStopped;
  final bool showInFinancial;

  String get typeLabelAr => switch (type) {
    'asset' => 'أصول',
    'liability' => 'خصوم',
    'equity' => 'حقوق ملكية',
    'revenue' => 'إيرادات',
    'expense' => 'مصروفات',
    _ => type,
  };
}

class Party {
  const Party({
    required this.id,
    required this.kind, // customer supplier both
    required this.name,
    required this.phone,
    required this.address,
    required this.creditLimitMinor,
    this.balanceMinor = 0,
  });
  final String id;
  final String kind;
  final String name;
  final String phone;
  final String address;
  final int creditLimitMinor;
  final int balanceMinor;

  String get kindLabelAr => switch (kind) {
    'customer' => 'عميل',
    'supplier' => 'مورد',
    _ => 'عميل ومورد',
  };
}

class ItemGroup {
  const ItemGroup({required this.id, required this.name});
  final String id;
  final String name;
}

class Warehouse {
  const Warehouse({required this.id, required this.name});
  final String id;
  final String name;
}

class ItemInfo {
  const ItemInfo({
    required this.id,
    required this.name,
    required this.barcode,
    required this.groupId,
    required this.groupName,
    required this.unitName,
    required this.salePriceMinor,
    required this.wholesalePriceMinor,
    required this.purchasePriceMinor,
    required this.minQtyMilli,
    required this.qtyMilli,
    required this.avgCostMinor,
    this.nameEn = '',
    this.itemNo = '',
    this.extraBarcodes = '',
    this.saleCurrency = 'YER',
    this.purchaseCurrency = 'YER',
    this.minSalePriceMinor = 0,
    this.maxSalePriceMinor = 0,
    this.specialPriceMinor = 0,
    this.shelf = '',
    this.itemType = 'goods',
    this.isStopped = false,
    this.allowBelowCost = false,
    this.allowNegative = false,
    this.defaultQtyMilli = 1000,
    this.profitBps = 0,
    this.expiryDate = '',
  });
  final String id;
  final String name;
  final String barcode;
  final String? groupId;
  final String groupName;
  final String unitName;
  final int salePriceMinor;
  final int wholesalePriceMinor;
  final int purchasePriceMinor;
  final int minQtyMilli;
  final int qtyMilli;
  final int avgCostMinor;
  final String nameEn;
  final String itemNo;
  final String extraBarcodes;
  final String saleCurrency;
  final String purchaseCurrency;
  final int minSalePriceMinor;
  final int maxSalePriceMinor;
  final int specialPriceMinor;
  final String shelf;
  final String itemType;
  final bool isStopped;
  final bool allowBelowCost;
  final bool allowNegative;
  final int defaultQtyMilli;
  final int profitBps;
  final String expiryDate;

  bool get isLowStock => qtyMilli <= minQtyMilli;
}

class DocLineInput {
  const DocLineInput({
    required this.itemId,
    required this.qtyMilli,
    required this.unitPriceMinor,
    this.unitName = '',
    this.unitFactorMilli = 1000,
    this.bonusQtyMilli = 0,
    this.notes = '',
  });
  final String itemId;
  final int qtyMilli; // entered quantity in the selected unit
  final int unitPriceMinor; // price per selected unit
  final String unitName;
  final int unitFactorMilli; // base units per selected unit x1000
  final int bonusQtyMilli; // free quantity in selected unit
  final String notes;

  int get baseQtyMilli => (qtyMilli * unitFactorMilli) ~/ 1000;
  int get bonusBaseQtyMilli => (bonusQtyMilli * unitFactorMilli) ~/ 1000;
}

class ItemUnit {
  const ItemUnit({
    required this.id,
    required this.itemId,
    required this.unitName,
    required this.factorMilli,
    required this.purchasePriceMinor,
    required this.minSalePriceMinor,
    required this.salePriceMinor,
    required this.wholesalePriceMinor,
    required this.specialPriceMinor,
    required this.maxSalePriceMinor,
    required this.barcode,
    required this.extraBarcodes,
    required this.forStock,
    required this.forPurchase,
    required this.forSale,
  });
  final String id;
  final String itemId;
  final String unitName;
  final int factorMilli;
  final int purchasePriceMinor;
  final int minSalePriceMinor;
  final int salePriceMinor;
  final int wholesalePriceMinor;
  final int specialPriceMinor;
  final int maxSalePriceMinor;
  final String barcode;
  final String extraBarcodes;
  final bool forStock;
  final bool forPurchase;
  final bool forSale;
}

class DocumentInput {
  const DocumentInput({
    required this.kind,
    required this.date,
    required this.lines,
    this.partyId,
    this.warehouseId,
    this.currencyCode = 'YER',
    this.rateScaled = rateScale,
    this.onCredit = false,
    this.cashAccountCode = Acc.cash,
    this.discountMinor = 0,
    this.taxBps = 0,
    this.notes = '',
    this.referenceNo = '',
    this.paidMinor,
    this.dueDate = '',
    this.checkNo = '',
    this.costCenter = '',
    this.branchName = '',
    this.truckNo = '',
    this.batchNo = '',
    this.originalDocumentId,
    this.discountBps = 0,
    this.extraChargesMinor = 0,
  });
  final DocKind kind;
  final String date; // yyyy-mm-dd
  final List<DocLineInput> lines;
  final String? partyId;
  final String? warehouseId;
  final String currencyCode;
  final int rateScaled;
  final bool onCredit;
  final String cashAccountCode;
  final int discountMinor; // document currency
  final int taxBps;
  final String notes;
  final String referenceNo;
  final int? paidMinor; // document currency; null = full cash or full credit
  final String dueDate;
  final String checkNo;
  final String costCenter;
  final String branchName;
  final String truckNo;
  final String batchNo;
  final String? originalDocumentId;
  final int discountBps;
  final int extraChargesMinor; // purchase landed charges, doc currency

  int get grossMinor =>
      lines.fold(0, (s, l) => s + lineTotalMinor(l.qtyMilli, l.unitPriceMinor));
  int get netMinor => grossMinor - discountMinor;
  int get taxMinor => percentOfMinor(netMinor, taxBps);
  int get totalMinor => netMinor + taxMinor;
  int get payableMinor => totalMinor + extraChargesMinor;
}

class DocumentRecord {
  const DocumentRecord({
    required this.id,
    required this.kind,
    required this.number,
    required this.date,
    required this.status, // draft posted reversed
    required this.partyId,
    required this.partyName,
    required this.warehouseId,
    required this.currencyCode,
    required this.rateScaled,
    required this.onCredit,
    required this.cashAccountCode,
    required this.grossMinor,
    required this.discountMinor,
    required this.taxBps,
    required this.taxMinor,
    required this.totalMinor,
    required this.totalBaseMinor,
    required this.notes,
    this.referenceNo = '',
    this.paidMinor = 0,
    this.dueDate = '',
    this.checkNo = '',
    this.costCenter = '',
    this.branchName = '',
    this.truckNo = '',
    this.batchNo = '',
    this.originalDocumentId,
    this.discountBps = 0,
    this.extraChargesMinor = 0,
    this.createdBy = '',
  });
  final String id;
  final DocKind kind;
  final String number;
  final String date;
  final String status;
  final String? partyId;
  final String partyName;
  final String? warehouseId;
  final String currencyCode;
  final int rateScaled;
  final bool onCredit;
  final String cashAccountCode;
  final int grossMinor;
  final int discountMinor;
  final int taxBps;
  final int taxMinor;
  final int totalMinor;
  final int totalBaseMinor;
  final String notes;
  final String referenceNo;
  final int paidMinor;
  final String dueDate;
  final String checkNo;
  final String costCenter;
  final String branchName;
  final String truckNo;
  final String batchNo;
  final String? originalDocumentId;
  final int discountBps;
  final int extraChargesMinor;
  final String createdBy;

  String get statusLabelAr => switch (status) {
    'draft' => 'مسودة',
    'posted' => 'مرحّل',
    'reversed' => 'معكوس',
    _ => status,
  };
}

class DocumentLineRecord {
  const DocumentLineRecord({
    required this.id,
    required this.itemId,
    required this.itemName,
    required this.qtyMilli,
    required this.unitPriceMinor,
    required this.lineTotalMinor,
    required this.costMinor,
    this.unitName = '',
    this.unitQtyMilli = 0,
    this.unitFactorMilli = 1000,
    this.bonusQtyMilli = 0,
    this.notes = '',
  });
  final String id;
  final String itemId;
  final String itemName;
  final int qtyMilli;
  final int unitPriceMinor;
  final int lineTotalMinor;
  final int costMinor;
  final String unitName;
  final int unitQtyMilli;
  final int unitFactorMilli;
  final int bonusQtyMilli;
  final String notes;
}

class VoucherRecord {
  const VoucherRecord({
    required this.id,
    required this.kind, // receipt payment
    required this.number,
    required this.date,
    required this.status,
    required this.partyId,
    required this.partyName,
    required this.amountMinor,
    required this.currencyCode,
    required this.rateScaled,
    required this.amountBaseMinor,
    required this.cashAccountCode,
    required this.otherAccountCode,
    required this.notes,
    this.dueDate = '',
    this.checkNo = '',
    this.invoiceNo = '',
    this.costCenter = '',
    this.branchName = '',
    this.payerName = '',
    this.referenceNo = '',
  });
  final String id;
  final String kind;
  final String number;
  final String date;
  final String status;
  final String? partyId;
  final String partyName;
  final int amountMinor;
  final String currencyCode;
  final int rateScaled;
  final int amountBaseMinor;
  final String cashAccountCode;
  final String otherAccountCode;
  final String notes;
  final String dueDate;
  final String checkNo;
  final String invoiceNo;
  final String costCenter;
  final String branchName;
  final String payerName;
  final String referenceNo;

  String get kindLabelAr => kind == 'receipt' ? 'سند قبض' : 'سند صرف';
  String get statusLabelAr => switch (status) {
    'draft' => 'مسودة',
    'posted' => 'مرحّل',
    'reversed' => 'معكوس',
    _ => status,
  };
}

class JournalRecord {
  const JournalRecord({
    required this.id,
    required this.number,
    required this.date,
    required this.status,
    required this.sourceType,
    required this.sourceId,
    required this.memo,
    required this.totalMinor,
    this.costCenter = '',
    this.branchName = '',
    this.referenceNo = '',
    this.journalType = 'daily',
  });
  final String id;
  final String number;
  final String date;
  final String status;
  final String sourceType;
  final String? sourceId;
  final String memo;
  final int totalMinor;
  final String costCenter;
  final String branchName;
  final String referenceNo;
  final String journalType;
}

class JournalLineRecord {
  const JournalLineRecord({
    required this.accountCode,
    required this.accountName,
    required this.debitMinor,
    required this.creditMinor,
    required this.partyName,
    required this.memo,
  });
  final String accountCode;
  final String accountName;
  final int debitMinor;
  final int creditMinor;
  final String partyName;
  final String memo;
}

class UserRecord {
  const UserRecord({
    required this.id,
    required this.name,
    required this.role, // admin accountant cashier stock
    required this.isActive,
  });
  final String id;
  final String name;
  final String role;
  final bool isActive;

  String get roleLabelAr => switch (role) {
    'admin' => 'مدير النظام',
    'accountant' => 'محاسب',
    'cashier' => 'كاشير',
    'stock' => 'أمين مخزون',
    _ => role,
  };
}

class AuditRecord {
  const AuditRecord({
    required this.createdAt,
    required this.actor,
    required this.action,
    required this.entity,
    required this.details,
  });
  final String createdAt;
  final String actor;
  final String action;
  final String entity;
  final String details;
}

class ReportRow {
  const ReportRow({
    required this.label,
    this.subLabel = '',
    this.debitMinor = 0,
    this.creditMinor = 0,
    this.balanceMinor = 0,
    this.qtyMilli = 0,
    this.count = 0,
    this.date = '',
  });
  final String label;
  final String subLabel;
  final int debitMinor;
  final int creditMinor;
  final int balanceMinor;
  final int qtyMilli;
  final int count;
  final String date;
}

class DashboardData {
  const DashboardData({
    required this.todaySalesBaseMinor,
    required this.monthSalesBaseMinor,
    required this.monthPurchasesBaseMinor,
    required this.cashBalanceMinor,
    required this.receivablesMinor,
    required this.payablesMinor,
    required this.inventoryValueMinor,
    required this.lowStockCount,
    required this.draftCount,
    required this.customersCount,
    required this.itemsCount,
  });
  final int todaySalesBaseMinor;
  final int monthSalesBaseMinor;
  final int monthPurchasesBaseMinor;
  final int cashBalanceMinor;
  final int receivablesMinor;
  final int payablesMinor;
  final int inventoryValueMinor;
  final int lowStockCount;
  final int draftCount;
  final int customersCount;
  final int itemsCount;
}

class ShiftInfo {
  const ShiftInfo({
    required this.id,
    required this.name,
    required this.fromTime,
    required this.toTime,
    required this.overtime,
    required this.isActive,
  });
  final String id;
  final String name;
  final String fromTime;
  final String toTime;
  final bool overtime;
  final bool isActive;
}

class JobType {
  const JobType({required this.id, required this.name});
  final String id;
  final String name;
}

class BranchInfo {
  const BranchInfo({required this.id, required this.name});
  final String id;
  final String name;
}

class EmployeeInfo {
  const EmployeeInfo({
    required this.id,
    required this.name,
    required this.jobName,
    required this.branchName,
    required this.salaryAccountCode,
  });
  final String id;
  final String name;
  final String jobName;
  final String branchName;
  final String salaryAccountCode;
}
