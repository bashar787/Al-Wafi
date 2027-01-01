import 'package:flutter/material.dart';

import '../core/accounting.dart';
import '../data/db.dart';
import '../data/models.dart';
import 'common.dart';

// ---------------------------------------------------------------------------
// Shared small helpers
// ---------------------------------------------------------------------------

String _errText(Object e) => e is StateError
    ? e.message
    : e is ArgumentError
    ? '${e.message}'
    : '$e';

IconData _kindIcon(DocKind kind) => switch (kind) {
  DocKind.sale => Icons.point_of_sale_outlined,
  DocKind.purchase => Icons.shopping_bag_outlined,
  DocKind.saleReturn => Icons.assignment_return_outlined,
  DocKind.purchaseReturn => Icons.undo_outlined,
  DocKind.quotation => Icons.request_quote_outlined,
  DocKind.purchaseOrder => Icons.receipt_long_outlined,
};

/// Cash/bank account options taken from settings (acc_cash / acc_bank).
List<({String code, String name})> _cashOptions(AlWafiDb db) {
  final accounts = db.accounts(withBalances: false);
  String nameOf(String code, String fallback) {
    for (final a in accounts) {
      if (a.code == code) return a.nameAr;
    }
    return fallback;
  }

  var cashCode = db.setting('acc_cash', Acc.cash);
  if (cashCode.isEmpty) cashCode = Acc.cash;
  var bankCode = db.setting('acc_bank', Acc.bank);
  if (bankCode.isEmpty) bankCode = Acc.bank;
  final opts = <({String code, String name})>[
    (code: cashCode, name: nameOf(cashCode, 'الصندوق')),
  ];
  if (bankCode != cashCode) {
    opts.add((code: bankCode, name: nameOf(bankCode, 'البنك')));
  }
  return opts;
}

Map<String, String> _accountNames(AlWafiDb db) => {
  for (final a in db.accounts(withBalances: false)) a.code: a.nameAr,
};

Map<String, String> _currencySymbols(AlWafiDb db) => {
  for (final c in db.currencies()) c.code: c.symbol,
};

Widget _dropdown<T>({
  required String label,
  required T? value,
  required List<DropdownMenuItem<T>> items,
  required ValueChanged<T?> onChanged,
  IconData? icon,
}) {
  return DropdownButtonFormField<T>(
    value: value,
    isExpanded: true,
    decoration: fieldDeco(label, icon: icon),
    items: items,
    onChanged: onChanged,
  );
}

Widget _numField(
  TextEditingController controller,
  String label, {
  ValueChanged<String>? onChanged,
  bool enabled = true,
  String? hint,
}) {
  return TextField(
    controller: controller,
    enabled: enabled,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    textDirection: TextDirection.ltr,
    decoration: fieldDeco(label, hint: hint),
    onChanged: onChanged,
  );
}

Widget _totalRow(String label, String value, {bool bold = false}) {
  final style = bold
      ? const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)
      : null;
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(child: Text(label, style: style)),
        Text(value, style: style),
      ],
    ),
  );
}

/// Optional date field: empty means "not set" (shows «الكل»/«بدون»).
class _OptionalDateField extends StatelessWidget {
  const _OptionalDateField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.emptyLabel = 'بدون',
  });

  final String label;
  final String value; // yyyy-mm-dd or ''
  final ValueChanged<String> onChanged;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final v = await pickDate(context, value.isEmpty ? todayIso() : value);
        if (v != null) onChanged(v);
      },
      child: InputDecorator(
        decoration: fieldDeco(label, icon: Icons.calendar_month_outlined)
            .copyWith(
              suffixIcon: value.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'مسح التاريخ',
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () => onChanged(''),
                    ),
            ),
        child: Text(value.isEmpty ? emptyLabel : value),
      ),
    );
  }
}

/// Party balance label: debit balance (party owes us) is «عليكم»,
/// credit balance (we owe the party) is «لكم».
String _partyBalanceLabel(int balanceMinor) => balanceMinor > 0
    ? 'عليكم (مستحق لنا)'
    : balanceMinor < 0
    ? 'لكم (مستحق له)'
    : 'متوازن';

/// Current party balance (base currency, debit - credit). The parties
/// query already computes it; there is no dedicated partyBalance() in
/// AlWafiDb yet, so read it from there.
int? _lookupPartyBalance(AlWafiDb db, String partyId) {
  for (final party in db.parties()) {
    if (party.id == partyId) return party.balanceMinor;
  }
  return null;
}

Widget _partyBalanceBanner(String partyLabel, int balanceMinor) {
  final color = balanceMinor > 0
      ? Colors.orange.shade800
      : balanceMinor < 0
      ? Colors.green.shade700
      : Colors.grey.shade700;
  return Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Card(
      color: color.withValues(alpha: 0.08),
      child: ListTile(
        dense: true,
        leading: Icon(Icons.account_balance_wallet_outlined, color: color),
        title: Text(
          'رصيد $partyLabel الحالي: ${money(balanceMinor.abs())} '
          '— ${_partyBalanceLabel(balanceMinor)}',
          style: TextStyle(fontWeight: FontWeight.bold, color: color),
        ),
        subtitle: const Text('بالعملة الأساسية، قبل هذا المستند'),
      ),
    ),
  );
}

Widget _infoRow(String label, String value) {
  if (value.isEmpty) return const SizedBox.shrink();
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 130,
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        Expanded(child: Text(value)),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// Documents list
// ---------------------------------------------------------------------------

class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({
    super.key,
    required this.db,
    required this.kinds,
    required this.title,
  });

  final AlWafiDb db;
  final List<DocKind> kinds;
  final String title;

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  String _search = '';
  String? _status; // null = all
  String _fromDate = '';
  String _toDate = '';
  List<DocumentRecord> _docs = const [];
  Map<String, String> _symbols = const {};

  bool get _hasFilter =>
      _search.trim().isNotEmpty ||
      _status != null ||
      _fromDate.isNotEmpty ||
      _toDate.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final results = widget.db.searchDocuments(
      query: _search.trim(),
      status: _status,
      fromDate: _fromDate.isEmpty ? null : _fromDate,
      toDate: _toDate.isEmpty ? null : _toDate,
      limit: 1000,
    );
    _docs = results.where((d) => widget.kinds.contains(d.kind)).toList()
      ..sort((a, b) {
        final d = b.date.compareTo(a.date);
        return d != 0 ? d : b.number.compareTo(a.number);
      });
    _symbols = _currencySymbols(widget.db);
  }

  void _refresh() => setState(_load);

  List<DocumentRecord> get _filtered => _docs;

  Future<void> _open(DocumentRecord? doc, DocKind kind) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _DocumentEditorScreen(
          db: widget.db,
          kind: kind,
          allowedKinds: widget.kinds,
          existingId: doc?.id,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _add() async {
    if (widget.kinds.isEmpty) return;
    if (widget.kinds.length == 1) {
      await _open(null, widget.kinds.first);
      return;
    }
    final kind = await showModalBottomSheet<DocKind>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                'اختر نوع المستند',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            for (final k in widget.kinds)
              ListTile(
                leading: Icon(_kindIcon(k)),
                title: Text(k.labelAr),
                onTap: () => Navigator.pop(ctx, k),
              ),
          ],
        ),
      ),
    );
    if (kind != null && mounted) await _open(null, kind);
  }

  Future<void> _convertQuotation(DocumentRecord d) async {
    try {
      final saleId = widget.db.convertQuotationToSale(d.id);
      if (!mounted) return;
      showOk(context, 'تم تحويل عرض السعر ${d.number} إلى مسودة فاتورة بيع');
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => _DocumentEditorScreen(
            db: widget.db,
            kind: DocKind.sale,
            allowedKinds: const [DocKind.sale],
            existingId: saleId,
          ),
        ),
      );
      if (mounted) _refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _post(DocumentRecord d) async {
    try {
      widget.db.postDocument(d.id);
      if (!mounted) return;
      showOk(
        context,
        d.kind.affectsStock ? 'تم ترحيل ${d.number}' : 'تم اعتماد ${d.number}',
      );
      _refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _reverse(DocumentRecord d) async {
    final ok = await confirmDialog(
      context,
      'عكس المستند',
      'سيتم عكس ${d.kind.labelAr} ${d.number} مع قيده وحركته المخزنية. '
          'هل أنت متأكد؟',
    );
    if (!ok || !mounted) return;
    try {
      widget.db.reverseDocument(d.id);
      if (!mounted) return;
      showOk(context, 'تم عكس ${d.number}');
      _refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _delete(DocumentRecord d) async {
    final ok = await confirmDialog(
      context,
      'حذف المسودة',
      'سيتم حذف المسودة ${d.number} نهائياً. هل أنت متأكد؟',
    );
    if (!ok || !mounted) return;
    try {
      widget.db.deleteDocument(d.id);
      if (!mounted) return;
      showOk(context, 'تم حذف ${d.number}');
      _refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final docs = _filtered;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('جديد'),
      ),
      body: Column(
        children: [
          SearchField(
            hint: 'بحث برقم المستند أو الطرف أو المرجع',
            onChanged: (v) => setState(() {
              _search = v;
              _load();
            }),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                for (final (value, label) in const <(String?, String)>[
                  (null, 'الكل'),
                  ('draft', 'مسودة'),
                  ('posted', 'مرحّل'),
                  ('reversed', 'معكوس'),
                ])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text(label),
                      selected: _status == value,
                      onSelected: (_) => setState(() {
                        _status = value;
                        _load();
                      }),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: _OptionalDateField(
                    label: 'من تاريخ',
                    value: _fromDate,
                    emptyLabel: 'الكل',
                    onChanged: (v) => setState(() {
                      _fromDate = v;
                      _load();
                    }),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _OptionalDateField(
                    label: 'إلى تاريخ',
                    value: _toDate,
                    emptyLabel: 'الكل',
                    onChanged: (v) => setState(() {
                      _toDate = v;
                      _load();
                    }),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: docs.isEmpty
                ? EmptyState(
                    _hasFilter
                        ? 'لا توجد نتائج مطابقة للبحث أو الفلتر.'
                        : 'لا توجد مستندات بعد.\nاضغط «جديد» لإنشاء أول مستند.',
                    icon: Icons.receipt_long_outlined,
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
                    itemCount: docs.length,
                    itemBuilder: (context, i) => _tile(docs[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _tile(DocumentRecord d) {
    final symbol = _symbols[d.currencyCode] ?? d.currencyCode;
    final subtitle = StringBuffer()
      ..write(d.date)
      ..write(' • ')
      ..write(d.partyName.isEmpty ? 'بدون طرف' : d.partyName);
    if (widget.kinds.length > 1) subtitle.write('\n${d.kind.labelAr}');
    final remaining = d.totalMinor + d.extraChargesMinor - d.paidMinor;
    subtitle.write(
      '\nالواصل: ${money(d.paidMinor, symbol)}'
      ' • المتبقي: ${money(remaining, symbol)}',
    );
    if (d.dueDate.isNotEmpty) subtitle.write('\nالاستحقاق: ${d.dueDate}');
    if (d.referenceNo.isNotEmpty) {
      subtitle.write('\nالمرجع: ${d.referenceNo}');
    }
    return Card(
      child: ListTile(
        leading: Icon(_kindIcon(d.kind)),
        title: Text(
          d.number,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(subtitle.toString()),
        isThreeLine: true,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  money(d.totalMinor, symbol),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                statusChip(d.status, d.statusLabelAr),
              ],
            ),
            PopupMenuButton<String>(
              onSelected: (action) {
                switch (action) {
                  case 'open':
                    _open(d, d.kind);
                  case 'convert':
                    _convertQuotation(d);
                  case 'post':
                    _post(d);
                  case 'reverse':
                    _reverse(d);
                  case 'delete':
                    _delete(d);
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'open',
                  child: Text(d.status == 'draft' ? 'فتح وتعديل' : 'عرض'),
                ),
                if (d.status == 'draft')
                  PopupMenuItem(
                    value: 'post',
                    child: Text(d.kind.affectsStock ? 'ترحيل' : 'اعتماد'),
                  ),
                if (d.status == 'draft')
                  const PopupMenuItem(value: 'delete', child: Text('حذف')),
                if (d.kind == DocKind.quotation && d.status != 'reversed')
                  const PopupMenuItem(
                    value: 'convert',
                    child: Text('تحويل لفاتورة بيع'),
                  ),
                if (d.status == 'posted')
                  const PopupMenuItem(value: 'reverse', child: Text('عكس')),
              ],
            ),
          ],
        ),
        onTap: () => _open(d, d.kind),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Document editor / viewer
// ---------------------------------------------------------------------------

enum _PayMode { cash, credit, partial }

extension on _PayMode {
  String get labelAr => switch (this) {
    _PayMode.cash => 'نقدي',
    _PayMode.credit => 'آجل',
    _PayMode.partial => 'جزئي',
  };
}

class _Line {
  _Line({
    required this.item,
    required int qtyMilli,
    required int priceMinor,
    this.units = const [],
    String unitName = '',
    int unitFactorMilli = 1000,
    int bonusQtyMilli = 0,
    this.notes = '',
    this.lastSaleMinor,
    this.lastPurchaseMinor,
    this.lastPartyMinor,
  }) : qtyCtrl = TextEditingController(text: formatQtyMilli(qtyMilli)),
       priceCtrl = TextEditingController(text: formatMinor(priceMinor)),
       bonusCtrl = TextEditingController(
         text: bonusQtyMilli > 0 ? formatQtyMilli(bonusQtyMilli) : '',
       ) {
    // Match the saved unit (if any) against the item's defined units.
    for (final u in units) {
      if (u.unitName == unitName &&
          u.factorMilli == unitFactorMilli &&
          !(unitName == item.unitName && unitFactorMilli == 1000)) {
        selectedUnit = u;
        break;
      }
    }
    if (selectedUnit == null &&
        unitName.isNotEmpty &&
        !(unitName == item.unitName && unitFactorMilli == 1000)) {
      // Unit no longer defined for the item: keep it as a synthetic entry
      // so editing the draft does not silently change quantities.
      selectedUnit = ItemUnit(
        id: 'saved:$unitName:$unitFactorMilli',
        itemId: item.id,
        unitName: unitName,
        factorMilli: unitFactorMilli,
        purchasePriceMinor: 0,
        minSalePriceMinor: 0,
        salePriceMinor: 0,
        wholesalePriceMinor: 0,
        specialPriceMinor: 0,
        maxSalePriceMinor: 0,
        barcode: '',
        extraBarcodes: '',
        forStock: false,
        forPurchase: true,
        forSale: true,
      );
      units = [...units, selectedUnit!];
    }
  }

  final ItemInfo item;
  final TextEditingController qtyCtrl;
  final TextEditingController priceCtrl;
  final TextEditingController bonusCtrl;
  List<ItemUnit> units;
  ItemUnit? selectedUnit; // null = base unit
  final String notes;
  int? lastSaleMinor;
  int? lastPurchaseMinor;
  int? lastPartyMinor;

  String get unitName => selectedUnit?.unitName ?? item.unitName;
  int get unitFactorMilli => selectedUnit?.factorMilli ?? 1000;
  int get qtyMilliOrZero => parseQtyToMilli(qtyCtrl.text) ?? 0;
  int get priceMinorOrZero => parseMoneyToMinor(priceCtrl.text) ?? 0;
  int get bonusQtyMilliOrZero => parseQtyToMilli(bonusCtrl.text) ?? 0;
  int get totalMinor => lineTotalMinor(qtyMilliOrZero, priceMinorOrZero);

  void dispose() {
    qtyCtrl.dispose();
    priceCtrl.dispose();
    bonusCtrl.dispose();
  }
}

class _DocumentEditorScreen extends StatefulWidget {
  const _DocumentEditorScreen({
    super.key,
    required this.db,
    required this.kind,
    required this.allowedKinds,
    this.existingId,
  });

  final AlWafiDb db;
  final DocKind kind;
  final List<DocKind> allowedKinds;
  final String? existingId;

  @override
  State<_DocumentEditorScreen> createState() => _DocumentEditorScreenState();
}

class _DocumentEditorScreenState extends State<_DocumentEditorScreen> {
  late DocKind _kind;
  DocumentRecord? _record;
  String? _existingId;
  bool _saving = false;

  String _date = todayIso();
  String? _partyId;
  String? _warehouseId;
  String _currencyCode = 'YER';
  String _cashCode = Acc.cash;
  _PayMode _payMode = _PayMode.cash;

  List<Party> _parties = const [];
  List<Warehouse> _warehouses = const [];
  List<CurrencyInfo> _currencies = const [];
  List<({String code, String name})> _cashOpts = const [];

  final _rateCtrl = TextEditingController();
  final _paidCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _discountCtrl = TextEditingController();
  final _taxCtrl = TextEditingController();
  // Extra header fields (ExpansionTile «حقول إضافية»).
  String _dueDate = '';
  final _checkCtrl = TextEditingController();
  final _costCenterCtrl = TextEditingController();
  final _branchCtrl = TextEditingController();
  final _discountPctCtrl = TextEditingController();
  final _truckCtrl = TextEditingController();
  final _batchCtrl = TextEditingController();
  final _extraChargesCtrl = TextEditingController();
  String? _originalDocumentId;
  List<DocumentRecord> _originalDocs = const [];
  int? _partyBalanceMinor;
  final List<_Line> _lines = [];

  bool get _isReturn =>
      _kind == DocKind.saleReturn || _kind == DocKind.purchaseReturn;

  late final bool _showOnlyStocked;
  late final bool _lastCustomerPrice;
  late final bool _lastSupplierPrice;
  late final bool _lastPurchaseInSale;
  late final bool _clearAfterSave;

  bool get _readOnly => _record != null && _record!.status != 'draft';
  bool get _isNew => _existingId == null;

  @override
  void initState() {
    super.initState();
    final db = widget.db;
    _kind = widget.kind;
    _existingId = widget.existingId;
    _showOnlyStocked = db.setting('show_only_stocked_items') == '1';
    _lastCustomerPrice = db.setting('last_customer_price', '1') == '1';
    _lastSupplierPrice = db.setting('last_supplier_price', '1') == '1';
    _lastPurchaseInSale = db.setting('last_purchase_in_sale', '1') == '1';
    _clearAfterSave = db.setting('clear_after_save', '1') == '1';

    _warehouses = db.warehouses();
    _currencies = db.currencies();
    _cashOpts = _cashOptions(db);
    if (_warehouses.isNotEmpty) _warehouseId = _warehouses.first.id;
    if (_cashOpts.isNotEmpty) _cashCode = _cashOpts.first.code;
    final base = _baseCurrency();
    if (base != null) {
      _currencyCode = base.code;
      _rateCtrl.text = formatRateScaled(base.rateScaled);
    }
    final defaultTaxBps = int.tryParse(db.setting('default_tax_bps', '0')) ?? 0;
    if (defaultTaxBps > 0) _taxCtrl.text = formatMinor(defaultTaxBps);

    if (_existingId != null) {
      _record = db.documentById(_existingId!);
      final r = _record;
      if (r != null) {
        _kind = r.kind;
        _date = r.date;
        _partyId = r.partyId;
        _warehouseId = _warehouses.any((w) => w.id == r.warehouseId)
            ? r.warehouseId
            : null;
        _currencyCode = r.currencyCode;
        if (!_currencies.any((c) => c.code == r.currencyCode)) {
          _currencies = [
            ..._currencies,
            CurrencyInfo(
              code: r.currencyCode,
              nameAr: r.currencyCode,
              symbol: r.currencyCode,
              rateScaled: r.rateScaled,
              isBase: false,
            ),
          ];
        }
        _rateCtrl.text = formatRateScaled(r.rateScaled);
        _cashCode = r.cashAccountCode;
        if (!_cashOpts.any((o) => o.code == _cashCode)) {
          final names = _accountNames(db);
          _cashOpts = [
            ..._cashOpts,
            (code: _cashCode, name: names[_cashCode] ?? _cashCode),
          ];
        }
        _payMode = r.onCredit
            ? _PayMode.credit
            : (r.paidMinor < r.totalMinor + r.extraChargesMinor
                  ? _PayMode.partial
                  : _PayMode.cash);
        if (_payMode == _PayMode.partial) {
          _paidCtrl.text = formatMinor(r.paidMinor);
        }
        _refCtrl.text = r.referenceNo;
        _notesCtrl.text = r.notes;
        _dueDate = r.dueDate;
        _checkCtrl.text = r.checkNo;
        _costCenterCtrl.text = r.costCenter;
        _branchCtrl.text = r.branchName;
        _truckCtrl.text = r.truckNo;
        _batchCtrl.text = r.batchNo;
        _originalDocumentId = r.originalDocumentId;
        if (r.discountBps > 0) {
          // Percentage-driven discount: leave the amount empty so it is
          // recomputed from the gross if the lines change.
          _discountPctCtrl.text = formatMinor(r.discountBps);
        } else if (r.discountMinor > 0) {
          _discountCtrl.text = formatMinor(r.discountMinor);
        }
        if (r.extraChargesMinor > 0) {
          _extraChargesCtrl.text = formatMinor(r.extraChargesMinor);
        }
        _taxCtrl.text = r.taxBps > 0 ? formatMinor(r.taxBps) : '';
        if (r.status == 'draft') {
          final itemsById = {for (final i in db.items(limit: 1000)) i.id: i};
          for (final l in db.documentLines(r.id)) {
            final item =
                itemsById[l.itemId] ??
                ItemInfo(
                  id: l.itemId,
                  name: l.itemName,
                  barcode: '',
                  groupId: null,
                  groupName: '',
                  unitName: l.unitName,
                  salePriceMinor: l.unitPriceMinor,
                  wholesalePriceMinor: 0,
                  purchasePriceMinor: l.unitPriceMinor,
                  minQtyMilli: 0,
                  qtyMilli: 0,
                  avgCostMinor: 0,
                );
            _lines.add(
              _makeLine(
                item,
                qtyMilli: l.unitQtyMilli == 0 ? l.qtyMilli : l.unitQtyMilli,
                priceMinor: l.unitPriceMinor,
                unitName: l.unitName,
                unitFactorMilli: l.unitFactorMilli,
                // Stored bonus is in base units; convert back to the
                // selected unit for editing.
                bonusQtyMilli: l.bonusQtyMilli == 0
                    ? 0
                    : divRound(l.bonusQtyMilli * 1000, l.unitFactorMilli),
                notes: l.notes,
              ),
            );
          }
        }
      }
    }
    _loadParties();
    _loadOriginalDocs();
    _refreshPartyBalance();
  }

  @override
  void dispose() {
    _rateCtrl.dispose();
    _paidCtrl.dispose();
    _refCtrl.dispose();
    _notesCtrl.dispose();
    _discountCtrl.dispose();
    _taxCtrl.dispose();
    _checkCtrl.dispose();
    _costCenterCtrl.dispose();
    _branchCtrl.dispose();
    _discountPctCtrl.dispose();
    _truckCtrl.dispose();
    _batchCtrl.dispose();
    _extraChargesCtrl.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  CurrencyInfo? _baseCurrency() {
    for (final c in _currencies) {
      if (c.isBase) return c;
    }
    return _currencies.isEmpty ? null : _currencies.first;
  }

  CurrencyInfo? _currencyInfo(String code) {
    for (final c in _currencies) {
      if (c.code == code) return c;
    }
    return null;
  }

  bool get _isBaseCurrency => _currencyInfo(_currencyCode)?.isBase ?? false;

  int? _rateScaledOrNull() {
    if (_isBaseCurrency) return rateScale;
    final r = parseRateScaled(_rateCtrl.text);
    return (r == null || r <= 0) ? null : r;
  }

  void _loadParties() {
    _parties = widget.db.parties(
      kind: _kind.isSalesSide ? 'customer' : 'supplier',
    );
    // Keep the currently selected party visible even if its kind changed.
    if (_partyId != null && !_parties.any((p) => p.id == _partyId)) {
      for (final p in widget.db.parties()) {
        if (p.id == _partyId) {
          _parties = [p, ..._parties];
          break;
        }
      }
    }
  }

  void _refreshPartyBalance() {
    _partyBalanceMinor = _partyId == null
        ? null
        : _lookupPartyBalance(widget.db, _partyId!);
  }

  /// Posted documents of the counterpart kind, for return documents:
  /// sale return -> sale, purchase return -> purchase.
  void _loadOriginalDocs() {
    if (!_isReturn) {
      _originalDocs = const [];
      return;
    }
    final counterpart = _kind == DocKind.saleReturn
        ? DocKind.sale
        : DocKind.purchase;
    var docs = widget.db
        .searchDocuments(status: 'posted', limit: 1000)
        .where((d) => d.kind == counterpart && d.id != _existingId)
        .toList();
    // Keep the saved original visible even if it is no longer posted.
    if (_originalDocumentId != null &&
        !docs.any((d) => d.id == _originalDocumentId)) {
      final saved = widget.db.documentById(_originalDocumentId!);
      if (saved != null) docs = [saved, ...docs];
    }
    _originalDocs = docs;
  }

  void _refreshLineLastPrices() {
    for (final l in _lines) {
      l.lastPartyMinor = _partyId == null
          ? null
          : widget.db.lastPrice(
              itemId: l.item.id,
              kind: _kind.isSalesSide ? DocKind.sale : DocKind.purchase,
              partyId: _partyId,
            );
    }
  }

  _Line _makeLine(
    ItemInfo item, {
    int? qtyMilli,
    int? priceMinor,
    String unitName = '',
    int unitFactorMilli = 1000,
    int bonusQtyMilli = 0,
    String notes = '',
  }) {
    return _Line(
      item: item,
      qtyMilli:
          qtyMilli ?? (item.defaultQtyMilli > 0 ? item.defaultQtyMilli : 1000),
      priceMinor: priceMinor ?? _defaultPriceMinor(item),
      units: widget.db.itemUnits(item.id),
      unitName: unitName,
      unitFactorMilli: unitFactorMilli,
      bonusQtyMilli: bonusQtyMilli,
      notes: notes,
      lastSaleMinor: widget.db.lastPrice(itemId: item.id, kind: DocKind.sale),
      lastPurchaseMinor: widget.db.lastPrice(
        itemId: item.id,
        kind: DocKind.purchase,
      ),
      lastPartyMinor: _partyId == null
          ? null
          : widget.db.lastPrice(
              itemId: item.id,
              kind: _kind.isSalesSide ? DocKind.sale : DocKind.purchase,
              partyId: _partyId,
            ),
    );
  }

  /// Price to pre-fill for a newly added line, in document currency.
  /// Item master prices are base-currency, so they are converted back when
  /// the document currency is foreign; last traded prices are taken as-is
  /// (assumed to be in the same currency as this document).
  int _defaultPriceMinor(ItemInfo item) {
    final rate = _rateScaledOrNull() ?? rateScale;
    int fromBase(int baseMinor) =>
        rate == rateScale ? baseMinor : convertMinorBack(baseMinor, rate);
    if (_kind.isSalesSide) {
      if (_lastCustomerPrice && _partyId != null) {
        final p = widget.db.lastPrice(
          itemId: item.id,
          kind: DocKind.sale,
          partyId: _partyId,
        );
        if (p != null) return p;
      }
      return fromBase(item.salePriceMinor);
    }
    if (_lastSupplierPrice && _partyId != null) {
      final p = widget.db.lastPrice(
        itemId: item.id,
        kind: DocKind.purchase,
        partyId: _partyId,
      );
      if (p != null) return p;
    }
    final last = widget.db.lastPrice(itemId: item.id, kind: DocKind.purchase);
    if (last != null) return last;
    return fromBase(item.purchasePriceMinor);
  }

  /// Price for a selected alternative unit, in document currency.
  /// Unit master prices are base-currency; fall back to scaling the
  /// base-unit price by the unit factor when no unit price is set.
  int _unitPriceMinor(_Line line, ItemUnit unit) {
    final rate = _rateScaledOrNull() ?? rateScale;
    int fromBase(int baseMinor) =>
        rate == rateScale ? baseMinor : convertMinorBack(baseMinor, rate);
    final master = _kind.isSalesSide
        ? unit.salePriceMinor
        : unit.purchasePriceMinor;
    if (master > 0) return fromBase(master);
    final basePrice = _kind.isSalesSide
        ? line.item.salePriceMinor
        : line.item.purchasePriceMinor;
    return fromBase(divRound(basePrice * unit.factorMilli, 1000));
  }

  void _addItem(ItemInfo item) {
    setState(() {
      for (final l in _lines) {
        if (l.item.id == item.id) {
          final step = item.defaultQtyMilli > 0 ? item.defaultQtyMilli : 1000;
          l.qtyCtrl.text = formatQtyMilli(l.qtyMilliOrZero + step);
          return;
        }
      }
      _lines.add(_makeLine(item));
    });
  }

  int get _grossMinor => _lines.fold<int>(0, (s, l) => s + l.totalMinor);
  int get _discountBpsOrZero => parsePercentToBps(_discountPctCtrl.text) ?? 0;

  /// Discount amount wins; otherwise the % is applied to the gross.
  int get _discountMinorOrZero {
    if (_discountCtrl.text.trim().isNotEmpty) {
      return parseMoneyToMinor(_discountCtrl.text) ?? 0;
    }
    return percentOfMinor(_grossMinor, _discountBpsOrZero);
  }

  int get _extraChargesMinorOrZero => _kind == DocKind.purchase
      ? (parseMoneyToMinor(_extraChargesCtrl.text) ?? 0)
      : 0;
  int get _taxBpsOrZero => parsePercentToBps(_taxCtrl.text) ?? 0;
  int get _netMinor => _grossMinor - _discountMinorOrZero;
  int get _taxMinor =>
      percentOfMinor(_netMinor > 0 ? _netMinor : 0, _taxBpsOrZero);
  int get _totalMinor => _netMinor + _taxMinor;
  int get _payableMinor => _totalMinor + _extraChargesMinorOrZero;

  ({DocumentInput? input, String? error}) _buildInput() {
    if (_date.isEmpty) return (input: null, error: 'اختر تاريخ المستند');
    if (_lines.isEmpty) {
      return (input: null, error: 'أضف صنفاً واحداً على الأقل');
    }
    final lines = <DocLineInput>[];
    for (final l in _lines) {
      final qty = parseQtyToMilli(l.qtyCtrl.text);
      if (qty == null || qty <= 0) {
        return (
          input: null,
          error: 'أدخل كمية صحيحة أكبر من صفر للصنف «${l.item.name}»',
        );
      }
      final price = parseMoneyToMinor(l.priceCtrl.text);
      if (price == null || price < 0) {
        return (input: null, error: 'أدخل سعراً صحيحاً للصنف «${l.item.name}»');
      }
      var bonus = 0;
      if (_kind == DocKind.purchase && l.bonusCtrl.text.trim().isNotEmpty) {
        final b = parseQtyToMilli(l.bonusCtrl.text);
        if (b == null || b < 0) {
          return (
            input: null,
            error: 'أدخل كمية بونص صحيحة للصنف «${l.item.name}»',
          );
        }
        bonus = b;
      } else if (l.bonusCtrl.text.trim().isNotEmpty) {
        bonus = l.bonusQtyMilliOrZero;
      }
      lines.add(
        DocLineInput(
          itemId: l.item.id,
          qtyMilli: qty,
          unitPriceMinor: price,
          unitName: l.unitName,
          unitFactorMilli: l.unitFactorMilli,
          bonusQtyMilli: bonus,
          notes: l.notes,
        ),
      );
    }
    if (_kind.affectsStock && _warehouseId == null) {
      return (input: null, error: 'اختر المخزن');
    }
    final rate = _rateScaledOrNull();
    if (rate == null) {
      return (
        input: null,
        error: 'أدخل سعر صرف صحيحاً أكبر من صفر لهذه العملة',
      );
    }
    var discountBps = 0;
    if (_discountPctCtrl.text.trim().isNotEmpty) {
      final pct = parsePercentToBps(_discountPctCtrl.text);
      if (pct == null || pct < 0 || pct > 10000) {
        return (input: null, error: 'أدخل نسبة خصم صحيحة بين 0 و100');
      }
      discountBps = pct;
    }
    var discount = 0;
    if (_discountCtrl.text.trim().isNotEmpty) {
      final d = parseMoneyToMinor(_discountCtrl.text);
      if (d == null || d < 0) {
        return (input: null, error: 'أدخل مبلغ خصم صحيحاً');
      }
      discount = d;
      discountBps = 0; // amount entered: it wins over the percentage
    } else if (discountBps > 0) {
      discount = percentOfMinor(_grossMinor, discountBps);
    }
    if (discount > _grossMinor) {
      return (input: null, error: 'الخصم أكبر من إجمالي المستند');
    }
    var extraCharges = 0;
    if (_kind == DocKind.purchase && _extraChargesCtrl.text.trim().isNotEmpty) {
      final x = parseMoneyToMinor(_extraChargesCtrl.text);
      if (x == null || x < 0) {
        return (input: null, error: 'أدخل مبلغ الأعباء الإضافية صحيحاً');
      }
      extraCharges = x;
    }
    var taxBps = 0;
    if (_taxCtrl.text.trim().isNotEmpty) {
      final t = parsePercentToBps(_taxCtrl.text);
      if (t == null || t < 0 || t > 10000) {
        return (input: null, error: 'أدخل نسبة ضريبة صحيحة بين 0 و100');
      }
      taxBps = t;
    }

    var onCredit = false;
    int? paidMinor;
    if (_kind.affectsStock) {
      switch (_payMode) {
        case _PayMode.cash:
          onCredit = false;
          paidMinor = null; // full amount
        case _PayMode.credit:
          if (_partyId == null) {
            return (
              input: null,
              error: _kind.isSalesSide
                  ? 'اختر العميل للبيع الآجل'
                  : 'اختر المورد للشراء الآجل',
            );
          }
          onCredit = true;
          paidMinor = null; // nothing paid
        case _PayMode.partial:
          final paid = parseMoneyToMinor(_paidCtrl.text);
          if (paid == null || paid < 0) {
            return (input: null, error: 'أدخل المبلغ الواصل صحيحاً');
          }
          if (paid > _payableMinor) {
            return (input: null, error: 'المبلغ الواصل أكبر من إجمالي المستند');
          }
          if (paid < _payableMinor && _partyId == null) {
            return (
              input: null,
              error: 'اختر الطرف لأن المتبقي سيُقيّد على حسابه',
            );
          }
          onCredit = false;
          paidMinor = paid;
      }
    }

    return (
      input: DocumentInput(
        kind: _kind,
        date: _date,
        lines: lines,
        partyId: _partyId,
        warehouseId: _warehouseId,
        currencyCode: _currencyCode,
        rateScaled: rate,
        onCredit: onCredit,
        cashAccountCode: _cashCode,
        discountMinor: discount,
        taxBps: taxBps,
        notes: _notesCtrl.text.trim(),
        referenceNo: _refCtrl.text.trim(),
        paidMinor: paidMinor,
        dueDate: _dueDate,
        checkNo: _checkCtrl.text.trim(),
        costCenter: _costCenterCtrl.text.trim(),
        branchName: _branchCtrl.text.trim(),
        truckNo: _isReturn ? _truckCtrl.text.trim() : '',
        batchNo: _isReturn ? _batchCtrl.text.trim() : '',
        originalDocumentId: _isReturn ? _originalDocumentId : null,
        discountBps: discountBps,
        extraChargesMinor: extraCharges,
      ),
      error: null,
    );
  }

  Future<void> _save({required bool post}) async {
    if (_saving || _readOnly) return;
    final built = _buildInput();
    if (built.error != null) {
      showError(context, built.error!);
      return;
    }
    setState(() => _saving = true);
    var savedDraft = false;
    try {
      final id = widget.db.saveDocument(built.input!, id: _existingId);
      _existingId = id;
      savedDraft = true;
      if (post) widget.db.postDocument(id);
      if (!mounted) return;
      final msg = post
          ? (_kind.affectsStock
                ? 'تم حفظ وترحيل المستند بنجاح'
                : 'تم حفظ واعتماد المستند بنجاح')
          : 'تم حفظ المسودة بنجاح';
      if (_clearAfterSave) {
        final messenger = ScaffoldMessenger.of(context);
        Navigator.of(context).pop(true);
        messenger.showSnackBar(SnackBar(content: Text(msg)));
      } else {
        showOk(context, msg);
        setState(() => _record = widget.db.documentById(id));
      }
    } catch (e) {
      if (!mounted) return;
      if (post && savedDraft) {
        showError(context, 'حُفظت المسودة لكن تعذّر الترحيل: ${_errText(e)}');
        setState(() => _record = widget.db.documentById(_existingId!));
      } else {
        showError(context, e);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _convertQuotation() async {
    var id = _existingId;
    if (id == null || _kind != DocKind.quotation) return;
    try {
      if (!_readOnly) {
        // Persist current edits first so the sale draft matches the screen.
        final built = _buildInput();
        if (built.error != null) {
          showError(context, built.error!);
          return;
        }
        id = widget.db.saveDocument(built.input!, id: id);
        _existingId = id;
        _record = widget.db.documentById(id);
      }
      final saleId = widget.db.convertQuotationToSale(id);
      if (!mounted) return;
      showOk(context, 'تم تحويل عرض السعر إلى مسودة فاتورة بيع');
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => _DocumentEditorScreen(
            db: widget.db,
            kind: DocKind.sale,
            allowedKinds: const [DocKind.sale],
            existingId: saleId,
          ),
        ),
      );
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _reverseRecord() async {
    final r = _record;
    if (r == null || r.status != 'posted') return;
    final ok = await confirmDialog(
      context,
      'عكس المستند',
      'سيتم عكس ${r.kind.labelAr} ${r.number} مع قيده وحركته المخزنية. '
          'هل أنت متأكد؟',
    );
    if (!ok || !mounted) return;
    try {
      widget.db.reverseDocument(r.id);
      if (!mounted) return;
      setState(() => _record = widget.db.documentById(r.id));
      showOk(context, 'تم عكس المستند');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _quickAddParty() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final isCustomer = _kind.isSalesSide;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isCustomer ? 'إضافة عميل سريعة' : 'إضافة مورد سريعة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: fieldDeco('الاسم'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              decoration: fieldDeco('رقم الهاتف (اختياري)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('إضافة'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      try {
        final id = widget.db.saveParty(
          kind: isCustomer ? 'customer' : 'supplier',
          name: nameCtrl.text,
          phone: phoneCtrl.text.trim(),
        );
        if (mounted) {
          setState(() {
            _loadParties();
            _partyId = id;
            _refreshPartyBalance();
            _refreshLineLastPrices();
          });
          showOk(context, 'تمت إضافة الطرف');
        }
      } catch (e) {
        if (mounted) showError(context, e);
      }
    }
    nameCtrl.dispose();
    phoneCtrl.dispose();
  }

  Future<void> _openPicker({required bool autofocus}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _ItemPickerSheet(
        db: widget.db,
        kind: _kind,
        autofocus: autofocus,
        showOnlyStocked: _showOnlyStocked,
        onPick: _addItem,
        qtyInDoc: (itemId) {
          for (final l in _lines) {
            if (l.item.id == itemId) return l.qtyMilliOrZero;
          }
          return 0;
        },
      ),
    );
    if (mounted) setState(() {});
  }

  void _onKindChanged(DocKind? kind) {
    if (kind == null || kind == _kind) return;
    setState(() {
      final sideChanged = kind.isSalesSide != _kind.isSalesSide;
      _kind = kind;
      if (sideChanged) {
        _partyId = null;
        _loadParties();
        _refreshPartyBalance();
      }
      _originalDocumentId = null;
      _loadOriginalDocs();
      _refreshLineLastPrices();
    });
  }

  void _onCurrencyChanged(String? code) {
    if (code == null) return;
    setState(() {
      _currencyCode = code;
      final c = _currencyInfo(code);
      _rateCtrl.text = (c == null || c.rateScaled <= 0)
          ? ''
          : formatRateScaled(c.rateScaled);
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = _record == null
        ? 'جديد: ${_kind.labelAr}'
        : '${_kind.labelAr} ${_record!.number}';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      bottomNavigationBar: _readOnly ? null : _quickBar(),
      body: _readOnly ? _buildView() : _buildForm(),
    );
  }

  Widget _quickBar() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          children: [
            IconButton.filledTonal(
              tooltip: 'إضافة صنف',
              onPressed: _saving ? null : () => _openPicker(autofocus: false),
              icon: const Icon(Icons.add_box_outlined),
            ),
            IconButton.filledTonal(
              tooltip: 'بحث عن صنف أو باركود',
              onPressed: _saving ? null : () => _openPicker(autofocus: true),
              icon: const Icon(Icons.search),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _saving ? null : () => _save(post: false),
                icon: const Icon(Icons.save_outlined),
                label: const Text('حفظ مسودة'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: _saving ? null : () => _save(post: true),
                icon: const Icon(Icons.check_circle_outline),
                label: Text(_kind.affectsStock ? 'حفظ وترحيل' : 'حفظ واعتماد'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildForm() {
    final symbol = _currencyInfo(_currencyCode)?.symbol ?? _currencyCode;
    final rate = _rateScaledOrNull();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: (_isNew && widget.allowedKinds.length > 1)
                  ? _dropdown<DocKind>(
                      label: 'نوع المستند',
                      value: _kind,
                      icon: _kindIcon(_kind),
                      items: [
                        for (final k in widget.allowedKinds)
                          DropdownMenuItem(value: k, child: Text(k.labelAr)),
                      ],
                      onChanged: _onKindChanged,
                    )
                  : InputDecorator(
                      decoration: fieldDeco(
                        'نوع المستند',
                        icon: _kindIcon(_kind),
                      ),
                      child: Text(_kind.labelAr),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DateField(
                label: 'التاريخ',
                value: _date,
                onChanged: (v) => setState(() => _date = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _dropdown<String?>(
                label: _kind.isSalesSide ? 'العميل' : 'المورد',
                value: _partyId,
                icon: Icons.person_outline,
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('بدون طرف (نقدي)'),
                  ),
                  for (final p in _parties)
                    DropdownMenuItem<String?>(
                      value: p.id,
                      child: Text(
                        p.phone.isEmpty ? p.name : '${p.name} • ${p.phone}',
                      ),
                    ),
                ],
                onChanged: (v) => setState(() {
                  _partyId = v;
                  _refreshPartyBalance();
                  _refreshLineLastPrices();
                }),
              ),
            ),
            IconButton.filledTonal(
              tooltip: 'إضافة طرف سريعة',
              onPressed: _quickAddParty,
              icon: const Icon(Icons.person_add_outlined),
            ),
          ],
        ),
        if (_partyId != null && _partyBalanceMinor != null)
          _partyBalanceBanner(
            _kind.isSalesSide ? 'العميل' : 'المورد',
            _partyBalanceMinor!,
          ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _dropdown<String>(
                label: 'المخزن',
                value: _warehouseId,
                icon: Icons.warehouse_outlined,
                items: [
                  for (final w in _warehouses)
                    DropdownMenuItem(value: w.id, child: Text(w.name)),
                ],
                onChanged: (v) => setState(() => _warehouseId = v),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _dropdown<String>(
                label: 'العملة',
                value: _currencyCode,
                icon: Icons.payments_outlined,
                items: [
                  for (final c in _currencies)
                    DropdownMenuItem(
                      value: c.code,
                      child: Text('${c.nameAr} (${c.symbol})'),
                    ),
                ],
                onChanged: _onCurrencyChanged,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _numField(
          _rateCtrl,
          'سعر الصرف (مقابل العملة الأساسية)',
          enabled: !_isBaseCurrency,
          hint: _isBaseCurrency ? '1' : 'أدخل سعر الصرف',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        if (_kind.affectsStock) ...[
          const Text(
            'طريقة الدفع',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final mode in _PayMode.values)
                ChoiceChip(
                  label: Text(mode.labelAr),
                  selected: _payMode == mode,
                  onSelected: (_) => setState(() => _payMode = mode),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_payMode != _PayMode.credit)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _dropdown<String>(
                    label: 'حساب الصندوق/البنك',
                    value: _cashCode,
                    icon: Icons.account_balance_wallet_outlined,
                    items: [
                      for (final o in _cashOpts)
                        DropdownMenuItem(value: o.code, child: Text(o.name)),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _cashCode = v);
                    },
                  ),
                ),
                if (_payMode == _PayMode.partial) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: _numField(
                      _paidCtrl,
                      'المبلغ الواصل',
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ],
            ),
          if (_payMode == _PayMode.partial)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'المتبقي على الطرف: '
                '${money(_payableMinor - (parseMoneyToMinor(_paidCtrl.text) ?? 0), symbol)}',
              ),
            ),
        ] else
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text(
                '${_kind.labelAr} لا يؤثر في المخزون أو الحسابات عند الاعتماد.',
              ),
            ),
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _refCtrl,
          decoration: fieldDeco(
            'رقم المرجع (اختياري)',
            icon: Icons.tag_outlined,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _notesCtrl,
          maxLines: 2,
          decoration: fieldDeco('البيان (اختياري)', icon: Icons.notes_outlined),
        ),
        const SizedBox(height: 12),
        Card(
          child: ExpansionTile(
            title: const Text('حقول إضافية'),
            leading: const Icon(Icons.tune_outlined),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _OptionalDateField(
                      label: 'تاريخ الاستحقاق',
                      value: _dueDate,
                      onChanged: (v) => setState(() => _dueDate = v),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _checkCtrl,
                      textDirection: TextDirection.ltr,
                      decoration: fieldDeco(
                        'رقم الشيك/التحويل',
                        icon: Icons.receipt_outlined,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _costCenterCtrl,
                      decoration: fieldDeco(
                        'مركز التكلفة',
                        icon: Icons.hub_outlined,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _branchCtrl,
                      decoration: fieldDeco(
                        'الفرع',
                        icon: Icons.storefront_outlined,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _numField(
                      _discountPctCtrl,
                      'خصم نسبة % (إن لم يُدخل مبلغ)',
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  if (_kind == DocKind.purchase) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: _numField(
                        _extraChargesCtrl,
                        'أعباء/مصاريف إضافية على التكلفة',
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ],
              ),
              if (_isReturn) ...[
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _truckCtrl,
                        decoration: fieldDeco(
                          'رقم الشاحنة/بيان الإنزال',
                          icon: Icons.local_shipping_outlined,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _batchCtrl,
                        decoration: fieldDeco(
                          'رقم الدفعة',
                          icon: Icons.inventory_2_outlined,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _dropdown<String?>(
                  label:
                      'المستند الأصلي (${_kind == DocKind.saleReturn ? 'فاتورة بيع مرحّلة' : 'فاتورة شراء مرحّلة'})',
                  value: _originalDocumentId,
                  icon: Icons.link_outlined,
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('بدون مستند أصلي'),
                    ),
                    for (final d in _originalDocs)
                      DropdownMenuItem<String?>(
                        value: d.id,
                        child: Text(
                          '${d.number} • ${d.date}'
                          '${d.partyName.isEmpty ? '' : ' • ${d.partyName}'}',
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _originalDocumentId = v),
                ),
              ],
            ],
          ),
        ),
        if (_kind == DocKind.quotation && _existingId != null) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _saving ? null : _convertQuotation,
            icon: const Icon(Icons.swap_horiz_outlined),
            label: const Text('تحويل لفاتورة بيع'),
          ),
        ],
        SectionTitle(
          'الأصناف',
          trailing: FilledButton.tonalIcon(
            onPressed: () => _openPicker(autofocus: false),
            icon: const Icon(Icons.add),
            label: const Text('إضافة صنف'),
          ),
        ),
        if (_lines.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'لا توجد أصناف بعد. اضغط «إضافة صنف» وابحث بالاسم أو الباركود.',
              textAlign: TextAlign.center,
            ),
          )
        else
          for (var i = 0; i < _lines.length; i++) _lineCard(i, symbol),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _numField(
                _discountCtrl,
                'خصم (مبلغ)',
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _numField(
                _taxCtrl,
                'ضريبة %',
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _totalRow('إجمالي الأصناف', money(_grossMinor, symbol)),
                _totalRow('الخصم', money(_discountMinorOrZero, symbol)),
                _totalRow('الصافي قبل الضريبة', money(_netMinor, symbol)),
                _totalRow(
                  'الضريبة (${formatMinor(_taxBpsOrZero)}%)',
                  money(_taxMinor, symbol),
                ),
                const Divider(),
                _totalRow(
                  'الإجمالي النهائي',
                  money(_totalMinor, symbol),
                  bold: true,
                ),
                if (_extraChargesMinorOrZero > 0) ...[
                  _totalRow(
                    'أعباء إضافية على التكلفة',
                    money(_extraChargesMinorOrZero, symbol),
                  ),
                  _totalRow(
                    'المستحق مع الأعباء',
                    money(_payableMinor, symbol),
                    bold: true,
                  ),
                ],
                if (rate != null && rate != rateScale)
                  _totalRow(
                    'بالعملة الأساسية',
                    money(convertMinor(_payableMinor, rate)),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _lineCard(int index, String symbol) {
    final line = _lines[index];
    final available = _warehouseId != null
        ? widget.db.stockOf(line.item.id, _warehouseId!).qtyMilli
        : line.item.qtyMilli;
    final info = StringBuffer()
      ..write('المتوفر: ${formatQtyMilli(available)} ${line.item.unitName}');
    if (line.item.itemNo.isNotEmpty) {
      info.write(' • رقم الصنف: ${line.item.itemNo}');
    }
    if (line.item.barcode.isNotEmpty) {
      info.write(' • باركود: ${line.item.barcode}');
    }
    if (line.lastPartyMinor != null) {
      info.write(
        _kind.isSalesSide
            ? ' • آخر بيع للعميل: ${money(line.lastPartyMinor!)}'
            : ' • آخر شراء من المورد: ${money(line.lastPartyMinor!)}',
      );
    } else if (_kind.isSalesSide && line.lastSaleMinor != null) {
      info.write(' • آخر بيع: ${money(line.lastSaleMinor!)}');
    } else if (!_kind.isSalesSide && line.lastPurchaseMinor != null) {
      info.write(' • آخر شراء: ${money(line.lastPurchaseMinor!)}');
    }
    if (_kind.isSalesSide &&
        _lastPurchaseInSale &&
        line.lastPurchaseMinor != null) {
      info.write(' • آخر شراء: ${money(line.lastPurchaseMinor!)}');
    }
    if (_kind.isSalesSide && line.item.minSalePriceMinor > 0) {
      info.write(' • حد أدنى للبيع: ${money(line.item.minSalePriceMinor)}');
    }
    if (line.item.isStopped) info.write(' • صنف موقوف');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    line.item.name,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: 'حذف السطر',
                  onPressed: () {
                    final removed = _lines[index];
                    setState(() => _lines.removeAt(index));
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => removed.dispose(),
                    );
                  },
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            Text(info.toString(), style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _numField(
                    line.qtyCtrl,
                    'الكمية',
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _numField(
                    line.priceCtrl,
                    'السعر',
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text('إجمالي السطر', style: TextStyle(fontSize: 12)),
                    Text(
                      money(line.totalMinor, symbol),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ],
            ),
            if (_lineUnits(line).isNotEmpty || _kind == DocKind.purchase) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_lineUnits(line).isNotEmpty)
                    Expanded(child: _unitDropdown(line))
                  else
                    const Spacer(),
                  if (_kind == DocKind.purchase) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: _numField(
                        line.bonusCtrl,
                        'بونص (مجاني، بنفس الوحدة)',
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Alternative units usable for this document side (excluding a unit
  /// identical to the base unit).
  List<ItemUnit> _lineUnits(_Line line) {
    return line.units.where((u) {
      if (u.unitName == line.item.unitName && u.factorMilli == 1000) {
        return false;
      }
      final usable = _kind.isSalesSide ? u.forSale : u.forPurchase;
      return usable || u.id == line.selectedUnit?.id;
    }).toList();
  }

  Widget _unitDropdown(_Line line) {
    final units = _lineUnits(line);
    return _dropdown<String>(
      label: 'الوحدة',
      value: line.selectedUnit?.id ?? '',
      icon: Icons.straighten_outlined,
      items: [
        DropdownMenuItem(
          value: '',
          child: Text(
            line.item.unitName.isEmpty
                ? 'الوحدة الأساسية'
                : '${line.item.unitName} (أساسية)',
          ),
        ),
        for (final u in units)
          DropdownMenuItem(
            value: u.id,
            child: Text('${u.unitName} (×${formatQtyMilli(u.factorMilli)})'),
          ),
      ],
      onChanged: (id) {
        setState(() {
          if (id == null || id.isEmpty) {
            line.selectedUnit = null;
            line.priceCtrl.text = formatMinor(_defaultPriceMinor(line.item));
          } else {
            final unit = units.firstWhere((u) => u.id == id);
            line.selectedUnit = unit;
            line.priceCtrl.text = formatMinor(_unitPriceMinor(line, unit));
          }
        });
      },
    );
  }

  Widget _buildView() {
    final r = _record!;
    final lines = widget.db.documentLines(r.id);
    final symbol = _currencyInfo(r.currencyCode)?.symbol ?? r.currencyCode;
    final warehouseName = () {
      for (final w in _warehouses) {
        if (w.id == r.warehouseId) return w.name;
      }
      return '';
    }();
    final cashName = () {
      for (final o in _cashOpts) {
        if (o.code == r.cashAccountCode) return o.name;
      }
      return r.cashAccountCode;
    }();
    final remainingMinor = r.totalMinor + r.extraChargesMinor - r.paidMinor;
    final payText = !r.kind.affectsStock
        ? ''
        : r.onCredit
        ? 'آجل — المتبقي ${money(remainingMinor, symbol)}'
        : r.paidMinor < r.totalMinor + r.extraChargesMinor
        ? 'جزئي — الواصل ${money(r.paidMinor, symbol)}، '
              'المتبقي ${money(remainingMinor, symbol)}'
        : 'نقدي';
    final originalNumber = () {
      if (r.originalDocumentId == null) return '';
      return widget.db.documentById(r.originalDocumentId!)?.number ?? '';
    }();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${r.kind.labelAr} ${r.number}',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            statusChip(r.status, r.statusLabelAr),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _infoRow('التاريخ', r.date),
                _infoRow(
                  'الطرف',
                  r.partyName.isEmpty ? 'بدون طرف' : r.partyName,
                ),
                _infoRow('المخزن', warehouseName),
                _infoRow(
                  'العملة',
                  '${r.currencyCode} • سعر الصرف ${formatRateScaled(r.rateScaled)}',
                ),
                _infoRow('طريقة الدفع', payText),
                if (r.kind.affectsStock && !r.onCredit)
                  _infoRow('حساب الصندوق/البنك', cashName),
                _infoRow('رقم المرجع', r.referenceNo),
                _infoRow('تاريخ الاستحقاق', r.dueDate),
                _infoRow('رقم الشيك/التحويل', r.checkNo),
                _infoRow('مركز التكلفة', r.costCenter),
                _infoRow('الفرع', r.branchName),
                _infoRow('رقم الشاحنة/بيان الإنزال', r.truckNo),
                _infoRow('رقم الدفعة', r.batchNo),
                _infoRow('المستند الأصلي', originalNumber),
                if (r.discountBps > 0)
                  _infoRow('نسبة الخصم', '${formatMinor(r.discountBps)}%'),
                _infoRow('أنشأه', r.createdBy),
                _infoRow('البيان', r.notes),
              ],
            ),
          ),
        ),
        const SectionTitle('الأصناف'),
        for (final l in lines)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(l.itemName),
              subtitle: Text(
                '${formatQtyMilli(l.unitQtyMilli == 0 ? l.qtyMilli : l.unitQtyMilli)}'
                '${l.unitName.isEmpty ? '' : ' ${l.unitName}'}'
                ' × ${money(l.unitPriceMinor, symbol)}'
                '${l.bonusQtyMilli > 0 ? ' • بونص: ${formatQtyMilli(divRound(l.bonusQtyMilli * 1000, l.unitFactorMilli))}' : ''}'
                '${l.notes.isEmpty ? '' : '\n${l.notes}'}',
              ),
              trailing: Text(
                money(l.lineTotalMinor, symbol),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _totalRow('إجمالي الأصناف', money(r.grossMinor, symbol)),
                _totalRow('الخصم', money(r.discountMinor, symbol)),
                _totalRow(
                  'الضريبة (${formatMinor(r.taxBps)}%)',
                  money(r.taxMinor, symbol),
                ),
                const Divider(),
                _totalRow(
                  'الإجمالي النهائي',
                  money(r.totalMinor, symbol),
                  bold: true,
                ),
                if (r.extraChargesMinor > 0) ...[
                  _totalRow(
                    'أعباء إضافية على التكلفة',
                    money(r.extraChargesMinor, symbol),
                  ),
                  _totalRow(
                    'المستحق مع الأعباء',
                    money(r.totalMinor + r.extraChargesMinor, symbol),
                    bold: true,
                  ),
                ],
                _totalRow('الواصل', money(r.paidMinor, symbol)),
                _totalRow('المتبقي', money(remainingMinor, symbol)),
                if (r.rateScaled != rateScale)
                  _totalRow('بالعملة الأساسية', money(r.totalBaseMinor)),
              ],
            ),
          ),
        ),
        if (r.kind == DocKind.quotation && r.status != 'reversed') ...[
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _convertQuotation,
            icon: const Icon(Icons.swap_horiz_outlined),
            label: const Text('تحويل لفاتورة بيع'),
          ),
        ],
        if (r.status == 'posted') ...[
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _reverseRecord,
            icon: const Icon(Icons.undo_outlined),
            label: const Text('عكس المستند'),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Item picker (search by any word or barcode)
// ---------------------------------------------------------------------------

class _ItemPickerSheet extends StatefulWidget {
  const _ItemPickerSheet({
    super.key,
    required this.db,
    required this.kind,
    required this.autofocus,
    required this.showOnlyStocked,
    required this.onPick,
    required this.qtyInDoc,
  });

  final AlWafiDb db;
  final DocKind kind;
  final bool autofocus;
  final bool showOnlyStocked;
  final ValueChanged<ItemInfo> onPick;
  final int Function(String itemId) qtyInDoc;

  @override
  State<_ItemPickerSheet> createState() => _ItemPickerSheetState();
}

class _ItemPickerSheetState extends State<_ItemPickerSheet> {
  final _searchCtrl = TextEditingController();
  late bool _onlyStocked;
  List<ItemInfo> _results = const [];

  @override
  void initState() {
    super.initState();
    _onlyStocked = widget.showOnlyStocked;
    _results = _runSearch('');
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<ItemInfo> _runSearch(String query) {
    final q = query.trim();
    List<ItemInfo> res;
    if (q.isEmpty) {
      res = widget.db.items(limit: 200);
    } else {
      final exact = widget.db.itemByBarcode(q);
      final words = q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      final seed = words.reduce((a, b) => a.length >= b.length ? a : b);
      res = widget.db.items(search: seed, limit: 200).where((item) {
        final hay =
            '${item.name} ${item.nameEn} ${item.itemNo} '
                    '${item.barcode} ${item.extraBarcodes}'
                .toLowerCase();
        return words.every((w) => hay.contains(w.toLowerCase()));
      }).toList();
      // Also match by item number / extra barcodes the seed search missed.
      if (res.isEmpty) {
        res = widget.db.items(limit: 500).where((item) {
          final hay =
              '${item.name} ${item.nameEn} ${item.itemNo} '
                      '${item.barcode} ${item.extraBarcodes}'
                  .toLowerCase();
          return words.every((w) => hay.contains(w.toLowerCase()));
        }).toList();
      }
      if (exact != null) {
        res.removeWhere((i) => i.id == exact.id);
        res.insert(0, exact);
      }
    }
    if (_onlyStocked) {
      res = res.where((i) => i.qtyMilli > 0).toList();
    }
    return res;
  }

  void _refresh() => setState(() => _results = _runSearch(_searchCtrl.text));

  void _pick(ItemInfo item) {
    if (item.isStopped) {
      showError(context, 'الصنف «${item.name}» موقوف ولا يمكن إضافته');
      return;
    }
    widget.onPick(item);
    // Refresh so the "in document" quantity badge updates; sheet stays open
    // so several items can be added in a row.
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final priceLabel = widget.kind.isSalesSide ? 'سعر البيع' : 'سعر الشراء';
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.82,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'اختر صنفاً',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('تم'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: TextField(
                controller: _searchCtrl,
                autofocus: widget.autofocus,
                decoration: fieldDeco(
                  'ابحث بأي كلمة من الاسم أو بالباركود',
                  icon: Icons.search,
                ),
                onChanged: (_) => _refresh(),
                onSubmitted: (v) {
                  final exact = widget.db.itemByBarcode(v.trim());
                  if (exact != null) {
                    _pick(exact);
                    _searchCtrl.clear();
                    _refresh();
                  }
                },
              ),
            ),
            CheckboxListTile(
              value: _onlyStocked,
              onChanged: (v) {
                setState(() => _onlyStocked = v ?? false);
                _refresh();
              },
              title: const Text('إظهار الأصناف ذات الكمية فقط'),
              controlAffinity: ListTileControlAffinity.leading,
              dense: true,
            ),
            Expanded(
              child: _results.isEmpty
                  ? const EmptyState(
                      'لا توجد أصناف مطابقة',
                      icon: Icons.inventory_2_outlined,
                    )
                  : ListView.builder(
                      itemCount: _results.length,
                      itemBuilder: (context, i) {
                        final item = _results[i];
                        final inDoc = widget.qtyInDoc(item.id);
                        final price = widget.kind.isSalesSide
                            ? item.salePriceMinor
                            : item.purchasePriceMinor;
                        final subtitle = StringBuffer()
                          ..write(
                            'المتوفر: ${formatQtyMilli(item.qtyMilli)} ${item.unitName}',
                          )
                          ..write(' • $priceLabel: ${money(price)}');
                        if (item.itemNo.isNotEmpty) {
                          subtitle.write(' • رقم: ${item.itemNo}');
                        }
                        if (item.barcode.isNotEmpty) {
                          subtitle.write(' • ${item.barcode}');
                        }
                        if (item.groupName.isNotEmpty) {
                          subtitle.write(' • ${item.groupName}');
                        }
                        if (item.isStopped) {
                          subtitle.write(' • موقوف');
                        }
                        return ListTile(
                          title: Text(item.name),
                          subtitle: Text(subtitle.toString()),
                          trailing: inDoc > 0
                              ? Chip(
                                  label: Text(
                                    'في المستند: ${formatQtyMilli(inDoc)}',
                                  ),
                                  visualDensity: VisualDensity.compact,
                                )
                              : const Icon(Icons.add_circle_outline),
                          onTap: () => _pick(item),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Vouchers (receipt / payment)
// ---------------------------------------------------------------------------

class VouchersScreen extends StatefulWidget {
  const VouchersScreen({super.key, required this.db, required this.kind});

  final AlWafiDb db;
  final String kind; // 'receipt' | 'payment'

  @override
  State<VouchersScreen> createState() => _VouchersScreenState();
}

class _VouchersScreenState extends State<VouchersScreen> {
  String _search = '';
  List<VoucherRecord> _vouchers = const [];
  Map<String, String> _names = const {};
  Map<String, String> _symbols = const {};

  bool get _isReceipt => widget.kind == 'receipt';
  String get _title => _isReceipt ? 'سندات القبض' : 'سندات الصرف';

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _vouchers = widget.db.vouchers(kind: widget.kind);
    _names = _accountNames(widget.db);
    _symbols = _currencySymbols(widget.db);
  }

  void _refresh() => setState(_load);

  List<VoucherRecord> get _filtered {
    final q = _search.trim().toLowerCase();
    if (q.isEmpty) return _vouchers;
    return _vouchers.where((v) {
      final hay =
          '${v.number} ${v.partyName} ${v.payerName} ${v.invoiceNo} '
                  '${v.checkNo} ${v.referenceNo} ${v.notes} '
                  '${_names[v.cashAccountCode] ?? ''} '
                  '${_names[v.otherAccountCode] ?? ''}'
              .toLowerCase();
      return q
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .every((w) => hay.contains(w));
    }).toList();
  }

  Future<void> _add() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _VoucherEditorScreen(db: widget.db, kind: widget.kind),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _reverse(VoucherRecord v, {bool confirm = true}) async {
    if (confirm) {
      final ok = await confirmDialog(
        context,
        'عكس السند',
        'سيتم عكس ${v.kindLabelAr} ${v.number} وقيده المحاسبي. '
            'هل أنت متأكد؟',
      );
      if (!ok || !mounted) return;
    }
    try {
      widget.db.reverseVoucher(v.id);
      if (!mounted) return;
      showOk(context, 'تم عكس ${v.number}');
      _refresh();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _showDetails(VoucherRecord v) async {
    final symbol = _symbols[v.currencyCode] ?? v.currencyCode;
    final reverse = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${v.kindLabelAr} ${v.number}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _infoRow('الحالة', v.statusLabelAr),
              _infoRow('التاريخ', v.date),
              _infoRow('الطرف', v.partyName.isEmpty ? 'بدون طرف' : v.partyName),
              _infoRow('المبلغ', money(v.amountMinor, symbol)),
              if (v.rateScaled != rateScale)
                _infoRow('بالعملة الأساسية', money(v.amountBaseMinor)),
              _infoRow(
                'حساب الصندوق/البنك',
                _names[v.cashAccountCode] ?? v.cashAccountCode,
              ),
              _infoRow(
                'الحساب الآخر',
                _names[v.otherAccountCode] ?? v.otherAccountCode,
              ),
              _infoRow('تاريخ الاستحقاق', v.dueDate),
              _infoRow('رقم الشيك/التحويل', v.checkNo),
              _infoRow('رقم الفاتورة', v.invoiceNo),
              _infoRow('مركز التكلفة', v.costCenter),
              _infoRow('الفرع', v.branchName),
              _infoRow(
                v.kind == 'receipt' ? 'اسم الدافع' : 'اسم المستلم',
                v.payerName,
              ),
              _infoRow('المرجع', v.referenceNo),
              _infoRow('البيان', v.notes),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إغلاق'),
          ),
          if (v.status == 'posted')
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('عكس السند'),
            ),
        ],
      ),
    );
    if (reverse == true && mounted) {
      await _reverse(v, confirm: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vouchers = _filtered;
    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: Text(_isReceipt ? 'سند قبض' : 'سند صرف'),
      ),
      body: Column(
        children: [
          SearchField(
            hint: 'بحث برقم السند أو الاسم أو رقم الفاتورة',
            onChanged: (v) => setState(() => _search = v),
          ),
          Expanded(
            child: vouchers.isEmpty
                ? EmptyState(
                    _vouchers.isEmpty
                        ? 'لا توجد سندات بعد.'
                        : 'لا توجد نتائج مطابقة للبحث.',
                    icon: Icons.receipt_outlined,
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
                    itemCount: vouchers.length,
                    itemBuilder: (context, i) {
                      final v = vouchers[i];
                      final symbol = _symbols[v.currencyCode] ?? v.currencyCode;
                      final subtitle = StringBuffer()
                        ..write(v.date)
                        ..write(' • ')
                        ..write(v.partyName.isEmpty ? 'بدون طرف' : v.partyName)
                        ..write(
                          '\n${_isReceipt ? 'إلى' : 'من'}: ${_names[v.cashAccountCode] ?? v.cashAccountCode}'
                          ' • ${_isReceipt ? 'من' : 'إلى'}: ${_names[v.otherAccountCode] ?? v.otherAccountCode}',
                        );
                      if (v.payerName.isNotEmpty) {
                        subtitle.write(
                          '\n${_isReceipt ? 'الدافع' : 'المستلم'}: ${v.payerName}',
                        );
                      }
                      if (v.invoiceNo.isNotEmpty) {
                        subtitle.write('\nالفاتورة: ${v.invoiceNo}');
                      }
                      if (v.notes.isNotEmpty) {
                        subtitle.write('\n${v.notes}');
                      }
                      final kindColor = _isReceipt
                          ? Colors.green.shade700
                          : Colors.red.shade700;
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: kindColor.withValues(alpha: 0.12),
                            child: Icon(
                              _isReceipt
                                  ? Icons.south_west_outlined
                                  : Icons.north_east_outlined,
                              color: kindColor,
                            ),
                          ),
                          title: Text(
                            v.number,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(subtitle.toString()),
                          isThreeLine: true,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    money(v.amountMinor, symbol),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: kindColor,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  statusChip(v.status, v.statusLabelAr),
                                ],
                              ),
                              if (v.status == 'posted')
                                PopupMenuButton<String>(
                                  onSelected: (action) {
                                    if (action == 'reverse') _reverse(v);
                                    if (action == 'view') _showDetails(v);
                                  },
                                  itemBuilder: (context) => const [
                                    PopupMenuItem(
                                      value: 'view',
                                      child: Text('عرض'),
                                    ),
                                    PopupMenuItem(
                                      value: 'reverse',
                                      child: Text('عكس'),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                          onTap: () => _showDetails(v),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _VoucherEditorScreen extends StatefulWidget {
  const _VoucherEditorScreen({super.key, required this.db, required this.kind});

  final AlWafiDb db;
  final String kind; // 'receipt' | 'payment'

  @override
  State<_VoucherEditorScreen> createState() => _VoucherEditorScreenState();
}

class _VoucherEditorScreenState extends State<_VoucherEditorScreen> {
  String _date = todayIso();
  String? _partyId;
  String? _otherCode;
  String _cashCode = Acc.cash;
  String _currencyCode = 'YER';
  bool _saving = false;

  List<Party> _parties = const [];
  List<AccountInfo> _otherAccounts = const [];
  List<CurrencyInfo> _currencies = const [];
  List<({String code, String name})> _cashOpts = const [];

  final _amountCtrl = TextEditingController();
  final _rateCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String _dueDate = '';
  final _checkCtrl = TextEditingController();
  final _invoiceCtrl = TextEditingController();
  final _costCenterCtrl = TextEditingController();
  final _branchCtrl = TextEditingController();
  final _payerCtrl = TextEditingController();
  int? _partyBalanceMinor;

  bool get _isReceipt => widget.kind == 'receipt';
  Color get _kindColor =>
      _isReceipt ? Colors.green.shade700 : Colors.red.shade700;

  String get _receivablesCode {
    final c = widget.db.setting('acc_customers', Acc.receivables);
    return c.isEmpty ? Acc.receivables : c;
  }

  String get _payablesCode {
    final c = widget.db.setting('acc_suppliers', Acc.payables);
    return c.isEmpty ? Acc.payables : c;
  }

  @override
  void initState() {
    super.initState();
    final db = widget.db;
    _parties = db.parties(kind: _isReceipt ? 'customer' : 'supplier');
    _cashOpts = _cashOptions(db);
    if (_cashOpts.isNotEmpty) _cashCode = _cashOpts.first.code;
    final cashCodes = _cashOpts.map((o) => o.code).toSet();
    _otherAccounts = db
        .accounts(withBalances: false)
        .where((a) => !a.isGroup && !cashCodes.contains(a.code))
        .toList();
    final preferred = _isReceipt ? _receivablesCode : _payablesCode;
    if (_otherAccounts.any((a) => a.code == preferred)) {
      _otherCode = preferred;
    } else if (_otherAccounts.isNotEmpty) {
      _otherCode = _otherAccounts.first.code;
    }
    _currencies = db.currencies();
    for (final c in _currencies) {
      if (c.isBase) {
        _currencyCode = c.code;
        _rateCtrl.text = formatRateScaled(c.rateScaled);
        break;
      }
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _rateCtrl.dispose();
    _refCtrl.dispose();
    _notesCtrl.dispose();
    _checkCtrl.dispose();
    _invoiceCtrl.dispose();
    _costCenterCtrl.dispose();
    _branchCtrl.dispose();
    _payerCtrl.dispose();
    super.dispose();
  }

  CurrencyInfo? _currencyInfo(String code) {
    for (final c in _currencies) {
      if (c.code == code) return c;
    }
    return null;
  }

  bool get _isBaseCurrency => _currencyInfo(_currencyCode)?.isBase ?? false;

  int? _rateScaledOrNull() {
    if (_isBaseCurrency) return rateScale;
    final r = parseRateScaled(_rateCtrl.text);
    return (r == null || r <= 0) ? null : r;
  }

  void _onCurrencyChanged(String? code) {
    if (code == null) return;
    setState(() {
      _currencyCode = code;
      final c = _currencyInfo(code);
      _rateCtrl.text = (c == null || c.rateScaled <= 0)
          ? ''
          : formatRateScaled(c.rateScaled);
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final amount = parseMoneyToMinor(_amountCtrl.text);
    if (amount == null || amount <= 0) {
      showError(context, 'أدخل مبلغاً صحيحاً أكبر من صفر');
      return;
    }
    final rate = _rateScaledOrNull();
    if (rate == null) {
      showError(context, 'أدخل سعر صرف صحيحاً أكبر من صفر لهذه العملة');
      return;
    }
    if (_otherCode == null) {
      showError(context, 'اختر الحساب الآخر');
      return;
    }
    if ((_otherCode == _receivablesCode || _otherCode == _payablesCode) &&
        _partyId == null) {
      showError(context, 'اختر الطرف لأن الحساب الآخر حساب ذمم');
      return;
    }
    setState(() => _saving = true);
    try {
      widget.db.addVoucher(
        kind: widget.kind,
        date: _date,
        amountMinor: amount,
        currencyCode: _currencyCode,
        rateScaled: rate,
        cashAccountCode: _cashCode,
        otherAccountCode: _otherCode!,
        partyId: _partyId,
        notes: _notesCtrl.text.trim(),
        referenceNo: _refCtrl.text.trim(),
        dueDate: _dueDate,
        checkNo: _checkCtrl.text.trim(),
        invoiceNo: _invoiceCtrl.text.trim(),
        costCenter: _costCenterCtrl.text.trim(),
        branchName: _branchCtrl.text.trim(),
        payerName: _payerCtrl.text.trim(),
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop(true);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            _isReceipt
                ? 'تم حفظ سند القبض وترحيله'
                : 'تم حفظ سند الصرف وترحيله',
          ),
        ),
      );
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final symbol = _currencyInfo(_currencyCode)?.symbol ?? _currencyCode;
    final amount = parseMoneyToMinor(_amountCtrl.text);
    final rate = _rateScaledOrNull();
    return Scaffold(
      appBar: AppBar(title: Text(_isReceipt ? 'سند قبض جديد' : 'سند صرف جديد')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: FilledButton.icon(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(backgroundColor: _kindColor),
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('حفظ وترحيل السند'),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          DateField(
            label: 'التاريخ',
            value: _date,
            onChanged: (v) => setState(() => _date = v),
          ),
          const SizedBox(height: 12),
          _dropdown<String?>(
            label: _isReceipt ? 'الطرف (العميل)' : 'الطرف (المورد)',
            value: _partyId,
            icon: Icons.person_outline,
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('بدون طرف'),
              ),
              for (final p in _parties)
                DropdownMenuItem<String?>(
                  value: p.id,
                  child: Text(
                    p.phone.isEmpty ? p.name : '${p.name} • ${p.phone}',
                  ),
                ),
            ],
            onChanged: (v) => setState(() {
              _partyId = v;
              _partyBalanceMinor = v == null
                  ? null
                  : _lookupPartyBalance(widget.db, v);
            }),
          ),
          if (_partyId != null && _partyBalanceMinor != null)
            _partyBalanceBanner(
              _isReceipt ? 'العميل' : 'المورد',
              _partyBalanceMinor!,
            ),
          const SizedBox(height: 12),
          _dropdown<String>(
            label: 'الحساب الآخر',
            value: _otherCode,
            icon: Icons.account_tree_outlined,
            items: [
              for (final a in _otherAccounts)
                DropdownMenuItem(
                  value: a.code,
                  child: Text('${a.code} - ${a.nameAr}'),
                ),
            ],
            onChanged: (v) => setState(() => _otherCode = v),
          ),
          const SizedBox(height: 12),
          _dropdown<String>(
            label: 'حساب الصندوق/البنك',
            value: _cashCode,
            icon: Icons.account_balance_wallet_outlined,
            items: [
              for (final o in _cashOpts)
                DropdownMenuItem(value: o.code, child: Text(o.name)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _cashCode = v);
            },
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _numField(
                  _amountCtrl,
                  'المبلغ',
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _dropdown<String>(
                  label: 'العملة',
                  value: _currencyCode,
                  icon: Icons.payments_outlined,
                  items: [
                    for (final c in _currencies)
                      DropdownMenuItem(
                        value: c.code,
                        child: Text('${c.nameAr} (${c.symbol})'),
                      ),
                  ],
                  onChanged: _onCurrencyChanged,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _numField(
            _rateCtrl,
            'سعر الصرف (مقابل العملة الأساسية)',
            enabled: !_isBaseCurrency,
            hint: _isBaseCurrency ? '1' : 'أدخل سعر الصرف',
            onChanged: (_) => setState(() {}),
          ),
          if (amount != null && rate != null && rate != rateScale)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'المبلغ بالعملة الأساسية: ${money(convertMinor(amount, rate))} '
                '(الأصل ${money(amount, symbol)})',
              ),
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _refCtrl,
            decoration: fieldDeco(
              'رقم المرجع (اختياري)',
              icon: Icons.tag_outlined,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notesCtrl,
            maxLines: 2,
            decoration: fieldDeco(
              'البيان (اختياري)',
              icon: Icons.notes_outlined,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ExpansionTile(
              title: const Text('حقول إضافية'),
              leading: const Icon(Icons.tune_outlined),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _OptionalDateField(
                        label: 'تاريخ الاستحقاق',
                        value: _dueDate,
                        onChanged: (v) => setState(() => _dueDate = v),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _checkCtrl,
                        textDirection: TextDirection.ltr,
                        decoration: fieldDeco(
                          'رقم الشيك/التحويل',
                          icon: Icons.receipt_outlined,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _invoiceCtrl,
                        textDirection: TextDirection.ltr,
                        decoration: fieldDeco(
                          'رقم الفاتورة',
                          icon: Icons.description_outlined,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _payerCtrl,
                        decoration: fieldDeco(
                          _isReceipt ? 'اسم الدافع' : 'اسم المستلم',
                          icon: Icons.person_outline,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _costCenterCtrl,
                        decoration: fieldDeco(
                          'مركز التكلفة',
                          icon: Icons.hub_outlined,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _branchCtrl,
                        decoration: fieldDeco(
                          'الفرع',
                          icon: Icons.storefront_outlined,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _balancesCard(),
        ],
      ),
    );
  }

  /// Current balances (base currency) before saving the voucher.
  Widget _balancesCard() {
    String balanceText(int balance) =>
        '${money(balance.abs())} ${balance > 0
                ? 'مدين'
                : balance < 0
                ? 'دائن'
                : ''}'
            .trim();
    final cashName = () {
      for (final o in _cashOpts) {
        if (o.code == _cashCode) return o.name;
      }
      return _cashCode;
    }();
    final otherName = () {
      for (final a in _otherAccounts) {
        if (a.code == _otherCode) return a.nameAr;
      }
      return _otherCode ?? '';
    }();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'الأرصدة الحالية قبل الحفظ (بالعملة الأساسية)',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            _totalRow(
              'رصيد $cashName',
              balanceText(widget.db.accountBalance(_cashCode)),
            ),
            if (_otherCode != null)
              _totalRow(
                'رصيد الحساب الآخر ($otherName)',
                balanceText(widget.db.accountBalance(_otherCode!)),
              ),
          ],
        ),
      ),
    );
  }
}
