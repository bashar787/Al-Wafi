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
  List<DocumentRecord> _docs = const [];
  Map<String, String> _symbols = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final all = <DocumentRecord>[];
    for (final k in widget.kinds) {
      all.addAll(widget.db.documents(kind: k));
    }
    all.sort((a, b) {
      final d = b.date.compareTo(a.date);
      return d != 0 ? d : b.number.compareTo(a.number);
    });
    _docs = all;
    _symbols = _currencySymbols(widget.db);
  }

  void _refresh() => setState(_load);

  List<DocumentRecord> get _filtered {
    final q = _search.trim().toLowerCase();
    return _docs.where((d) {
      if (_status != null && d.status != _status) return false;
      if (q.isEmpty) return true;
      return d.number.toLowerCase().contains(q) ||
          d.partyName.toLowerCase().contains(q) ||
          d.referenceNo.toLowerCase().contains(q);
    }).toList();
  }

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
            onChanged: (v) => setState(() => _search = v),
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
                      onSelected: (_) => setState(() => _status = value),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: docs.isEmpty
                ? EmptyState(
                    _docs.isEmpty
                        ? 'لا توجد مستندات بعد.\nاضغط «جديد» لإنشاء أول مستند.'
                        : 'لا توجد نتائج مطابقة للبحث أو الفلتر.',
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
        isThreeLine: widget.kinds.length > 1 || d.referenceNo.isNotEmpty,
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
    this.lastSaleMinor,
    this.lastPurchaseMinor,
  }) : qtyCtrl = TextEditingController(text: formatQtyMilli(qtyMilli)),
       priceCtrl = TextEditingController(text: formatMinor(priceMinor));

  final ItemInfo item;
  final TextEditingController qtyCtrl;
  final TextEditingController priceCtrl;
  final int? lastSaleMinor;
  final int? lastPurchaseMinor;

  int get qtyMilliOrZero => parseQtyToMilli(qtyCtrl.text) ?? 0;
  int get priceMinorOrZero => parseMoneyToMinor(priceCtrl.text) ?? 0;
  int get totalMinor => lineTotalMinor(qtyMilliOrZero, priceMinorOrZero);

  void dispose() {
    qtyCtrl.dispose();
    priceCtrl.dispose();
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
  final List<_Line> _lines = [];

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
            : (r.paidMinor < r.totalMinor ? _PayMode.partial : _PayMode.cash);
        if (_payMode == _PayMode.partial) {
          _paidCtrl.text = formatMinor(r.paidMinor);
        }
        _refCtrl.text = r.referenceNo;
        _notesCtrl.text = r.notes;
        if (r.discountMinor > 0) {
          _discountCtrl.text = formatMinor(r.discountMinor);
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
                  unitName: '',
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
                qtyMilli: l.qtyMilli,
                priceMinor: l.unitPriceMinor,
              ),
            );
          }
        }
      }
    }
    _loadParties();
  }

  @override
  void dispose() {
    _rateCtrl.dispose();
    _paidCtrl.dispose();
    _refCtrl.dispose();
    _notesCtrl.dispose();
    _discountCtrl.dispose();
    _taxCtrl.dispose();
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

  _Line _makeLine(ItemInfo item, {int qtyMilli = 1000, int? priceMinor}) {
    return _Line(
      item: item,
      qtyMilli: qtyMilli,
      priceMinor: priceMinor ?? _defaultPriceMinor(item),
      lastSaleMinor: widget.db.lastPrice(itemId: item.id, kind: DocKind.sale),
      lastPurchaseMinor: widget.db.lastPrice(
        itemId: item.id,
        kind: DocKind.purchase,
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

  void _addItem(ItemInfo item) {
    setState(() {
      for (final l in _lines) {
        if (l.item.id == item.id) {
          l.qtyCtrl.text = formatQtyMilli(l.qtyMilliOrZero + 1000);
          return;
        }
      }
      _lines.add(_makeLine(item));
    });
  }

  int get _grossMinor => _lines.fold<int>(0, (s, l) => s + l.totalMinor);
  int get _discountMinorOrZero => parseMoneyToMinor(_discountCtrl.text) ?? 0;
  int get _taxBpsOrZero => parsePercentToBps(_taxCtrl.text) ?? 0;
  int get _netMinor => _grossMinor - _discountMinorOrZero;
  int get _taxMinor =>
      percentOfMinor(_netMinor > 0 ? _netMinor : 0, _taxBpsOrZero);
  int get _totalMinor => _netMinor + _taxMinor;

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
      lines.add(
        DocLineInput(itemId: l.item.id, qtyMilli: qty, unitPriceMinor: price),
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
    var discount = 0;
    if (_discountCtrl.text.trim().isNotEmpty) {
      final d = parseMoneyToMinor(_discountCtrl.text);
      if (d == null || d < 0) {
        return (input: null, error: 'أدخل مبلغ خصم صحيحاً');
      }
      discount = d;
    }
    if (discount > _grossMinor) {
      return (input: null, error: 'الخصم أكبر من إجمالي المستند');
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
          if (paid > _totalMinor) {
            return (input: null, error: 'المبلغ الواصل أكبر من إجمالي المستند');
          }
          if (paid < _totalMinor && _partyId == null) {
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
      }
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
                onChanged: (v) => setState(() => _partyId = v),
              ),
            ),
            IconButton.filledTonal(
              tooltip: 'إضافة طرف سريعة',
              onPressed: _quickAddParty,
              icon: const Icon(Icons.person_add_outlined),
            ),
          ],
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
                '${money(_totalMinor - (parseMoneyToMinor(_paidCtrl.text) ?? 0), symbol)}',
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
                if (rate != null && rate != rateScale)
                  _totalRow(
                    'بالعملة الأساسية',
                    money(convertMinor(_totalMinor, rate)),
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
    if (line.item.barcode.isNotEmpty) {
      info.write(' • باركود: ${line.item.barcode}');
    }
    if (line.lastSaleMinor != null) {
      info.write(' • آخر بيع: ${money(line.lastSaleMinor!)}');
    }
    if (_kind.isSalesSide &&
        _lastPurchaseInSale &&
        line.lastPurchaseMinor != null) {
      info.write(' • آخر شراء: ${money(line.lastPurchaseMinor!)}');
    }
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
          ],
        ),
      ),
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
    final payText = !r.kind.affectsStock
        ? ''
        : r.onCredit
        ? 'آجل'
        : r.paidMinor < r.totalMinor
        ? 'جزئي — الواصل ${money(r.paidMinor, symbol)}، '
              'المتبقي ${money(r.totalMinor - r.paidMinor, symbol)}'
        : 'نقدي';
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
                '${formatQtyMilli(l.qtyMilli)} × ${money(l.unitPriceMinor, symbol)}',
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
                if (r.rateScaled != rateScale)
                  _totalRow('بالعملة الأساسية', money(r.totalBaseMinor)),
              ],
            ),
          ),
        ),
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
        final hay = '${item.name} ${item.barcode}'.toLowerCase();
        return words.every((w) => hay.contains(w.toLowerCase()));
      }).toList();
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
                        if (item.barcode.isNotEmpty) {
                          subtitle.write(' • ${item.barcode}');
                        }
                        if (item.groupName.isNotEmpty) {
                          subtitle.write(' • ${item.groupName}');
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
    return _vouchers
        .where(
          (v) =>
              v.number.toLowerCase().contains(q) ||
              v.partyName.toLowerCase().contains(q) ||
              v.notes.toLowerCase().contains(q),
        )
        .toList();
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
            hint: 'بحث برقم السند أو الطرف أو البيان',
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
                      if (v.notes.isNotEmpty) {
                        subtitle.write('\n${v.notes}');
                      }
                      return Card(
                        child: ListTile(
                          leading: Icon(
                            _isReceipt
                                ? Icons.south_west_outlined
                                : Icons.north_east_outlined,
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
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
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

  bool get _isReceipt => widget.kind == 'receipt';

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
            onChanged: (v) => setState(() => _partyId = v),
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
        ],
      ),
    );
  }
}
