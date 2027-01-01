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
  });
  final String id;
  final String code;
  final String nameAr;
  final String type; // asset liability equity revenue expense
  final String parentCode;
  final bool isGroup;
  final int balanceMinor; // debit - credit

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

  bool get isLowStock => qtyMilli <= minQtyMilli;
}

class DocLineInput {
  const DocLineInput({
    required this.itemId,
    required this.qtyMilli,
    required this.unitPriceMinor,
  });
  final String itemId;
  final int qtyMilli;
  final int unitPriceMinor;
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

  int get grossMinor =>
      lines.fold(0, (s, l) => s + lineTotalMinor(l.qtyMilli, l.unitPriceMinor));
  int get netMinor => grossMinor - discountMinor;
  int get taxMinor => percentOfMinor(netMinor, taxBps);
  int get totalMinor => netMinor + taxMinor;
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
  });
  final String id;
  final String itemId;
  final String itemName;
  final int qtyMilli;
  final int unitPriceMinor;
  final int lineTotalMinor;
  final int costMinor;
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
  });
  final String id;
  final String number;
  final String date;
  final String status;
  final String sourceType;
  final String? sourceId;
  final String memo;
  final int totalMinor;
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
