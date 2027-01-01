import 'package:flutter/material.dart';

import '../core/accounting.dart';
import '../data/db.dart';
import '../data/models.dart';
import 'common.dart';

enum _ReportKind {
  trialBalance,
  incomeStatement,
  balanceSheet,
  accountStatement,
  partyStatement,
  salesPurchaseSummary,
  inventoryValuation,
  lowStock,
  partyBalances,
}

extension _ReportKindX on _ReportKind {
  String get labelAr => switch (this) {
    _ReportKind.trialBalance => 'ميزان مراجعة',
    _ReportKind.incomeStatement => 'قائمة دخل',
    _ReportKind.balanceSheet => 'مركز مالي',
    _ReportKind.accountStatement => 'كشف حساب',
    _ReportKind.partyStatement => 'كشف طرف',
    _ReportKind.salesPurchaseSummary => 'ملخص مبيعات ومشتريات',
    _ReportKind.inventoryValuation => 'تقييم مخزون',
    _ReportKind.lowStock => 'تنبيه حد أدنى',
    _ReportKind.partyBalances => 'أرصدة عملاء وموردين',
  };

  IconData get icon => switch (this) {
    _ReportKind.trialBalance => Icons.balance_outlined,
    _ReportKind.incomeStatement => Icons.trending_up_outlined,
    _ReportKind.balanceSheet => Icons.account_balance_outlined,
    _ReportKind.accountStatement => Icons.receipt_long_outlined,
    _ReportKind.partyStatement => Icons.person_search_outlined,
    _ReportKind.salesPurchaseSummary => Icons.summarize_outlined,
    _ReportKind.inventoryValuation => Icons.inventory_2_outlined,
    _ReportKind.lowStock => Icons.warning_amber_outlined,
    _ReportKind.partyBalances => Icons.people_outline,
  };

  /// Reports filtered by a from/to date range.
  bool get needsRange => switch (this) {
    _ReportKind.trialBalance ||
    _ReportKind.incomeStatement ||
    _ReportKind.accountStatement ||
    _ReportKind.partyStatement ||
    _ReportKind.salesPurchaseSummary => true,
    _ => false,
  };
}

/// Financial and stock reports. All amounts are base-currency minor units
/// as returned by [AlWafiDb]; formatting goes through [formatMinor].
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.db});

  final AlWafiDb db;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  _ReportKind _report = _ReportKind.trialBalance;
  late String _from;
  late String _to;
  String? _accountCode;
  String? _partyId;

  /// all | customers | suppliers
  String _partyFilter = 'all';

  AlWafiDb get db => widget.db;

  String get _debitLabel {
    final v = db.setting('debit_label', 'عليكم').trim();
    return v.isEmpty ? 'عليكم' : v;
  }

  String get _creditLabel {
    final v = db.setting('credit_label', 'لكم').trim();
    return v.isEmpty ? 'لكم' : v;
  }

  bool get _showStatementTotals => db.setting('statement_totals', '1') == '1';

  @override
  void initState() {
    super.initState();
    _to = todayLabel();
    _from = '${_to.substring(0, 7)}-01';
    final accounts = db.accounts(withBalances: false).where((a) => !a.isGroup);
    if (accounts.any((a) => a.code == Acc.cash)) {
      _accountCode = Acc.cash;
    } else if (accounts.isNotEmpty) {
      _accountCode = accounts.first.code;
    }
    final parties = db.parties();
    if (parties.isNotEmpty) _partyId = parties.first.id;
  }

  /// "1,250 عليكم" for a debit balance, "300 لكم" for a credit balance.
  String _balanceText(int balanceMinor) {
    if (balanceMinor == 0) return '0';
    final label = balanceMinor > 0 ? _debitLabel : _creditLabel;
    return '${formatMinor(balanceMinor.abs())} $label';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('التقارير'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() {}),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<_ReportKind>(
            value: _report,
            decoration: fieldDeco('التقرير', icon: Icons.assessment_outlined),
            items: [
              for (final r in _ReportKind.values)
                DropdownMenuItem(
                  value: r,
                  child: Row(
                    children: [
                      Icon(r.icon, size: 20),
                      const SizedBox(width: 8),
                      Text(r.labelAr),
                    ],
                  ),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _report = v);
            },
          ),
          const SizedBox(height: 12),
          _filtersCard(),
          const SizedBox(height: 16),
          _reportBody(),
        ],
      ),
    );
  }

  Widget _filtersCard() {
    final children = <Widget>[];
    if (_report.needsRange) {
      children.add(
        Row(
          children: [
            Expanded(
              child: DateField(
                label: 'من تاريخ',
                value: _from,
                onChanged: (v) => setState(() => _from = v),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DateField(
                label: 'إلى تاريخ',
                value: _to,
                onChanged: (v) => setState(() => _to = v),
              ),
            ),
          ],
        ),
      );
    }
    if (_report == _ReportKind.balanceSheet) {
      children.add(
        DateField(
          label: 'حتى تاريخ',
          value: _to,
          onChanged: (v) => setState(() => _to = v),
        ),
      );
    }
    if (_report == _ReportKind.accountStatement) {
      final accounts = db
          .accounts(withBalances: false)
          .where((a) => !a.isGroup)
          .toList();
      children.add(const SizedBox(height: 12));
      children.add(
        DropdownButtonFormField<String>(
          value: accounts.any((a) => a.code == _accountCode)
              ? _accountCode
              : null,
          decoration: fieldDeco(
            'الحساب',
            icon: Icons.account_balance_wallet_outlined,
          ),
          hint: const Text('اختر حساباً'),
          items: [
            for (final a in accounts)
              DropdownMenuItem(
                value: a.code,
                child: Text('${a.code} — ${a.nameAr}'),
              ),
          ],
          onChanged: (v) => setState(() => _accountCode = v),
        ),
      );
    }
    if (_report == _ReportKind.partyStatement) {
      final parties = db.parties();
      children.add(const SizedBox(height: 12));
      if (parties.isEmpty) {
        children.add(const Text('لا يوجد عملاء أو موردون بعد.'));
      } else {
        children.add(
          DropdownButtonFormField<String>(
            value: parties.any((p) => p.id == _partyId) ? _partyId : null,
            decoration: fieldDeco('الطرف', icon: Icons.person_outline),
            hint: const Text('اختر عميلاً أو مورداً'),
            items: [
              for (final p in parties)
                DropdownMenuItem(
                  value: p.id,
                  child: Text('${p.name} (${p.kindLabelAr})'),
                ),
            ],
            onChanged: (v) => setState(() => _partyId = v),
          ),
        );
      }
    }
    if (_report == _ReportKind.partyBalances) {
      children.add(
        Wrap(
          spacing: 8,
          children: [
            for (final (value, label) in const [
              ('all', 'الكل'),
              ('customers', 'عملاء'),
              ('suppliers', 'موردون'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _partyFilter == value,
                onSelected: (_) => setState(() => _partyFilter = value),
              ),
          ],
        ),
      );
    }
    if (children.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('هذا التقرير يعرض الوضع الحالي دون فلترة بالتاريخ.'),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }

  Widget _reportBody() {
    if (_report.needsRange && _from.compareTo(_to) > 0) {
      return const EmptyState(
        'تاريخ البداية بعد تاريخ النهاية؛ صحّح الفترة.',
        icon: Icons.date_range_outlined,
      );
    }
    try {
      return switch (_report) {
        _ReportKind.trialBalance => _trialBalance(),
        _ReportKind.incomeStatement => _incomeStatement(),
        _ReportKind.balanceSheet => _balanceSheet(),
        _ReportKind.accountStatement => _accountStatement(),
        _ReportKind.partyStatement => _partyStatement(),
        _ReportKind.salesPurchaseSummary => _salesPurchaseSummary(),
        _ReportKind.inventoryValuation => _inventoryValuation(),
        _ReportKind.lowStock => _lowStock(),
        _ReportKind.partyBalances => _partyBalances(),
      };
    } catch (e) {
      return EmptyState('تعذر إنشاء التقرير: $e', icon: Icons.error_outline);
    }
  }

  // ---------- shared table helpers ----------

  /// Simple RTL table; [footer] is rendered as a bold totals row.
  Widget _table({
    required List<String> headers,
    required List<List<String>> rows,
    List<String>? footer,
    double firstColumnWidth = 240,
  }) {
    TextStyle? bold = const TextStyle(fontWeight: FontWeight.bold);
    Widget cell(String text, int column, {bool isFooter = false}) {
      final child = Text(
        text,
        style: isFooter ? bold : null,
        textAlign: column == 0 ? TextAlign.start : TextAlign.end,
      );
      return column == 0
          ? SizedBox(width: firstColumnWidth, child: child)
          : SizedBox(width: 130, child: child);
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columns: [
          for (var i = 0; i < headers.length; i++)
            DataColumn(label: cell(headers[i], i, isFooter: true)),
        ],
        rows: [
          for (final row in rows)
            DataRow(
              cells: [
                for (var i = 0; i < headers.length; i++)
                  DataCell(cell(i < row.length ? row[i] : '', i)),
              ],
            ),
          if (footer != null)
            DataRow(
              cells: [
                for (var i = 0; i < headers.length; i++)
                  DataCell(
                    cell(i < footer.length ? footer[i] : '', i, isFooter: true),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _card(String title, Widget child) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }

  Widget _totalLine(String label, String value, {Color? color}) {
    final style = Theme.of(context).textTheme.titleMedium
        ?.copyWith(fontWeight: FontWeight.bold, color: color);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }

  /// Label + balance table used by income statement and balance sheet.
  Widget _balanceRowsCard(String title, List<ReportRow> rows) {
    final total = rows.fold<int>(0, (s, r) => s + r.balanceMinor);
    return _card(
      title,
      rows.isEmpty
          ? const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text('لا توجد أرصدة في هذه الفترة.'),
            )
          : _table(
              headers: const ['الحساب', 'المبلغ'],
              rows: [
                for (final r in rows) [r.label, formatMinor(r.balanceMinor)],
              ],
              footer: ['الإجمالي', formatMinor(total)],
            ),
    );
  }

  // ---------- individual reports ----------

  Widget _trialBalance() {
    final rows = db.trialBalance(from: _from, to: _to);
    if (rows.isEmpty) {
      return const EmptyState('لا توجد حركات مرحّلة في هذه الفترة.');
    }
    final totalDebit = rows.fold<int>(0, (s, r) => s + r.debitMinor);
    final totalCredit = rows.fold<int>(0, (s, r) => s + r.creditMinor);
    final netBalance = rows.fold<int>(0, (s, r) => s + r.balanceMinor);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(
          'ميزان مراجعة من $_from إلى $_to',
          _table(
            headers: ['الحساب', 'مدين', 'دائن', 'الرصيد'],
            rows: [
              for (final r in rows)
                [
                  r.label,
                  formatMinor(r.debitMinor),
                  formatMinor(r.creditMinor),
                  _balanceText(r.balanceMinor),
                ],
            ],
            footer: [
              'إجمالي حركة الفترة',
              formatMinor(totalDebit),
              formatMinor(totalCredit),
              _balanceText(netBalance),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'الرصيد يشمل الرصيد الافتتاحي قبل بداية الفترة، '
            'لذلك قد يختلف عن الفرق بين مدين ودائن الفترة.',
          ),
        ),
      ],
    );
  }

  Widget _incomeStatement() {
    final result = db.incomeStatement(from: _from, to: _to);
    final net = result.netMinor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _balanceRowsCard('الإيرادات', result.revenue),
        const SizedBox(height: 12),
        _balanceRowsCard('المصروفات', result.expense),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: _totalLine(
              net >= 0 ? 'صافي الربح' : 'صافي الخسارة',
              formatMinor(net.abs()),
              color: net >= 0 ? Colors.green.shade700 : Colors.red.shade700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _balanceSheet() {
    final result = db.balanceSheet(asOf: _to);
    final totalAssets = result.assets.fold<int>(
      0,
      (s, r) => s + r.balanceMinor,
    );
    final totalLiabilities = result.liabilities.fold(
      0,
      (s, r) => s + r.balanceMinor,
    );
    final totalEquity = result.equity.fold<int>(
      0,
      (s, r) => s + r.balanceMinor,
    );
    final totalClaims = totalLiabilities + totalEquity + result.retainedMinor;
    final difference = totalAssets - totalClaims;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _balanceRowsCard('الأصول', result.assets),
        const SizedBox(height: 12),
        _balanceRowsCard('الخصوم', result.liabilities),
        const SizedBox(height: 12),
        _balanceRowsCard('حقوق الملكية', result.equity),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              children: [
                _totalLine(
                  'أرباح مرحّلة (صافي دخل متراكم)',
                  formatMinor(result.retainedMinor),
                ),
                const Divider(),
                _totalLine('إجمالي الأصول', formatMinor(totalAssets)),
                _totalLine(
                  'إجمالي الخصوم وحقوق الملكية والأرباح',
                  formatMinor(totalClaims),
                ),
                _totalLine(
                  difference == 0 ? 'المركز المالي متوازن' : 'فرق التوازن',
                  formatMinor(difference),
                  color: difference == 0
                      ? Colors.green.shade700
                      : Colors.red.shade700,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _statementTable(String title, List<ReportRow> rows) {
    if (rows.isEmpty) {
      return const EmptyState('لا توجد حركات في هذه الفترة.');
    }
    final totalDebit = rows.fold<int>(0, (s, r) => s + r.debitMinor);
    final totalCredit = rows.fold<int>(0, (s, r) => s + r.creditMinor);
    final finalBalance = rows.last.balanceMinor;
    return _card(
      title,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _table(
            headers: ['التاريخ', 'البيان', 'مدين', 'دائن', 'الرصيد'],
            firstColumnWidth: 110,
            rows: [
              for (final r in rows)
                [
                  r.date,
                  r.subLabel.isEmpty ? r.label : '${r.label} — ${r.subLabel}',
                  r.debitMinor == 0 ? '' : formatMinor(r.debitMinor),
                  r.creditMinor == 0 ? '' : formatMinor(r.creditMinor),
                  _balanceText(r.balanceMinor),
                ],
            ],
            footer: _showStatementTotals
                ? [
                    '',
                    'الإجمالي',
                    formatMinor(totalDebit),
                    formatMinor(totalCredit),
                    _balanceText(finalBalance),
                  ]
                : null,
          ),
          const Divider(),
          _totalLine('الرصيد النهائي', _balanceText(finalBalance)),
        ],
      ),
    );
  }

  Widget _accountStatement() {
    final code = _accountCode;
    if (code == null) {
      return const EmptyState(
        'اختر حساباً لعرض كشفه.',
        icon: Icons.account_balance_wallet_outlined,
      );
    }
    final account = db
        .accounts(withBalances: false)
        .where((a) => a.code == code)
        .firstOrNull;
    final title = account == null
        ? 'كشف حساب $code'
        : 'كشف حساب ${account.code} — ${account.nameAr}';
    final rows = db.accountStatement(accountCode: code, from: _from, to: _to);
    return _statementTable('$title\nمن $_from إلى $_to', rows);
  }

  Widget _partyStatement() {
    final partyId = _partyId;
    if (partyId == null) {
      return const EmptyState(
        'اختر عميلاً أو مورداً لعرض كشفه.',
        icon: Icons.person_outline,
      );
    }
    final party = db.parties().where((p) => p.id == partyId).firstOrNull;
    final title = party == null
        ? 'كشف طرف'
        : 'كشف ${party.kindLabelAr}: ${party.name}';
    final rows = db.partyStatement(partyId: partyId, from: _from, to: _to);
    // partyStatement has no opening row; the running balance covers only
    // the selected period, so say so explicitly.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _statementTable('$title\nمن $_from إلى $_to', rows),
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'رصيد كشف الطرف محسوب من حركات الفترة المحددة فقط؛ '
            'لرصيد الطرف الكلي راجع تقرير «أرصدة عملاء وموردين».',
          ),
        ),
      ],
    );
  }

  Widget _salesPurchaseSummary() {
    final rows = db.salesPurchaseSummary(from: _from, to: _to);
    if (rows.isEmpty) {
      return const EmptyState('لا توجد مستندات مرحّلة في هذه الفترة.');
    }
    int totalOf(DocKind kind) => rows
        .where((r) => r.label == kind.labelAr)
        .fold<int>(0, (s, r) => s + r.balanceMinor);
    final netSales = totalOf(DocKind.sale) - totalOf(DocKind.saleReturn);
    final netPurchases =
        totalOf(DocKind.purchase) - totalOf(DocKind.purchaseReturn);
    final totalCount = rows.fold<int>(0, (s, r) => s + r.count);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(
          'ملخص من $_from إلى $_to (بالعملة الأساسية)',
          _table(
            headers: const ['نوع المستند', 'العدد', 'الإجمالي'],
            rows: [
              for (final r in rows)
                [r.label, '${r.count}', formatMinor(r.balanceMinor)],
            ],
            footer: ['الإجمالي', '$totalCount', ''],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              children: [
                _totalLine(
                  'صافي المبيعات (بعد المردودات)',
                  formatMinor(netSales),
                ),
                _totalLine(
                  'صافي المشتريات (بعد المردودات)',
                  formatMinor(netPurchases),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _inventoryValuation() {
    final rows = db.inventoryValuation();
    if (rows.isEmpty) {
      return const EmptyState(
        'لا يوجد مخزون حالياً.',
        icon: Icons.inventory_2_outlined,
      );
    }
    final totalValue = rows.fold<int>(0, (s, r) => s + r.balanceMinor);
    return _card(
      'تقييم المخزون بمتوسط التكلفة',
      _table(
        headers: const ['الصنف', 'الكمية', 'القيمة'],
        rows: [
          for (final r in rows)
            [
              r.subLabel.isEmpty ? r.label : '${r.label}\n${r.subLabel}',
              formatQtyMilli(r.qtyMilli),
              formatMinor(r.balanceMinor),
            ],
        ],
        footer: [
          'الإجمالي (${rows.length} سطر مخزون)',
          '',
          formatMinor(totalValue),
        ],
      ),
    );
  }

  Widget _lowStock() {
    final rows = db.lowStock();
    if (rows.isEmpty) {
      return const EmptyState(
        'لا توجد أصناف وصلت إلى الحد الأدنى.',
        icon: Icons.check_circle_outline,
      );
    }
    return _card(
      'أصناف عند الحد الأدنى أو دونه (${rows.length})',
      _table(
        headers: const ['الصنف', 'المتوفر'],
        rows: [
          for (final r in rows)
            [
              r.subLabel.isEmpty ? r.label : '${r.label}\n${r.subLabel}',
              formatQtyMilli(r.qtyMilli),
            ],
        ],
      ),
    );
  }

  Widget _partyBalances() {
    var parties = db.parties();
    parties = switch (_partyFilter) {
      'customers' =>
        parties.where((p) => p.kind == 'customer' || p.kind == 'both').toList(),
      'suppliers' =>
        parties.where((p) => p.kind == 'supplier' || p.kind == 'both').toList(),
      _ => parties,
    };
    if (parties.isEmpty) {
      return const EmptyState(
        'لا يوجد أطراف في هذا التصنيف.',
        icon: Icons.people_outline,
      );
    }
    final debitTotal = parties
        .where((p) => p.balanceMinor > 0)
        .fold<int>(0, (s, p) => s + p.balanceMinor);
    final creditTotal = parties
        .where((p) => p.balanceMinor < 0)
        .fold<int>(0, (s, p) => s - p.balanceMinor);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _card(
          'أرصدة الأطراف',
          _table(
            headers: const ['الطرف', 'النوع', 'حد الائتمان', 'الرصيد'],
            rows: [
              for (final p in parties)
                [
                  p.name,
                  p.kindLabelAr,
                  p.creditLimitMinor == 0
                      ? '—'
                      : formatMinor(p.creditLimitMinor),
                  _balanceText(p.balanceMinor),
                ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              children: [
                _totalLine('إجمالي $_debitLabel', formatMinor(debitTotal)),
                _totalLine('إجمالي $_creditLabel', formatMinor(creditTotal)),
                const Divider(),
                _totalLine('الصافي', _balanceText(debitTotal - creditTotal)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
