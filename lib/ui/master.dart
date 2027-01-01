import 'package:flutter/material.dart';

import '../core/accounting.dart';
import '../data/db.dart';
import '../data/models.dart';
import 'common.dart';
import 'documents.dart';

// ---------------------------------------------------------------------------
// Shared small helpers (amounts are minor units, quantities milli-units).
// ---------------------------------------------------------------------------

/// Empty text means zero; invalid or negative input returns null.
int? _moneyOrZero(String input) {
  if (input.trim().isEmpty) return 0;
  final v = parseMoneyToMinor(input);
  return (v == null || v < 0) ? null : v;
}

int? _qtyOrZero(String input) {
  if (input.trim().isEmpty) return 0;
  final v = parseQtyToMilli(input);
  return (v == null || v < 0) ? null : v;
}

/// True when every whitespace-separated word of [query] appears in [haystack]
/// (search by any word, not only the full phrase).
bool _matchesAnyWord(String haystack, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  final h = haystack.toLowerCase();
  return q.split(RegExp(r'\s+')).every(h.contains);
}

Widget _numField(
  TextEditingController controller,
  String label, {
  IconData? icon,
  String? hint,
}) {
  return TextField(
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: fieldDeco(label, icon: icon, hint: hint),
  );
}

Widget _textField(
  TextEditingController controller,
  String label, {
  IconData? icon,
  String? hint,
  TextInputType? keyboardType,
}) {
  return TextField(
    controller: controller,
    keyboardType: keyboardType,
    decoration: fieldDeco(label, icon: icon, hint: hint),
  );
}

Widget _dropdown<T>({
  required String label,
  required T? value,
  required List<DropdownMenuItem<T>> items,
  required ValueChanged<T?> onChanged,
  IconData? icon,
}) {
  return InputDecorator(
    decoration: fieldDeco(label, icon: icon),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<T>(
        value: value,
        isExpanded: true,
        isDense: true,
        items: items,
        onChanged: onChanged,
      ),
    ),
  );
}

const _gap = SizedBox(height: 12);

Widget _dialogBody(List<Widget> children) {
  return ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 480),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

Widget _errorText(String? error) {
  if (error == null) return const SizedBox.shrink();
  return Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Text(
      error,
      style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
    ),
  );
}

/// Asks for a single name (warehouse / item group). Returns the trimmed name.
Future<String?> _askName(
  BuildContext context,
  String title,
  String label,
) async {
  final controller = TextEditingController();
  String? error;
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AlertDialog(
        title: Text(title),
        content: _dialogBody([
          _textField(controller, label, icon: Icons.label_outline),
          _errorText(error),
        ]),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final name = controller.text.trim();
              if (name.isEmpty) {
                setDialogState(() => error = '$label مطلوب');
                return;
              }
              Navigator.pop(ctx, name);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    ),
  );
  controller.dispose();
  return result;
}

// ---------------------------------------------------------------------------
// Accounts: chart of accounts, parties, vouchers, journals.
// ---------------------------------------------------------------------------

class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key, required this.db});
  final AlWafiDb db;

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  String _partySearch = '';
  String? _partyKind; // null = all, customer, supplier

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this)
      ..addListener(() {
        if (mounted) setState(() {});
      });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الحسابات'),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabs: const [
            Tab(icon: Icon(Icons.account_tree_outlined), text: 'شجرة الحسابات'),
            Tab(icon: Icon(Icons.people_outline), text: 'عملاء وموردون'),
            Tab(icon: Icon(Icons.receipt_long_outlined), text: 'سندات'),
            Tab(icon: Icon(Icons.menu_book_outlined), text: 'قيود يومية'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _accountsTab(),
          _partiesTab(),
          _vouchersTab(),
          _journalsTab(),
        ],
      ),
      floatingActionButton: switch (_tabs.index) {
        0 => FloatingActionButton.extended(
          onPressed: _addAccountDialog,
          icon: const Icon(Icons.add),
          label: const Text('حساب جديد'),
        ),
        1 => FloatingActionButton.extended(
          onPressed: () => _partyDialog(),
          icon: const Icon(Icons.person_add_outlined),
          label: const Text('طرف جديد'),
        ),
        3 => FloatingActionButton.extended(
          onPressed: _manualJournalDialog,
          icon: const Icon(Icons.post_add_outlined),
          label: const Text('قيد يدوي'),
        ),
        _ => null,
      },
    );
  }

  // ---- chart of accounts --------------------------------------------------

  int _depthOf(AccountInfo account, Map<String, AccountInfo> byCode) {
    var depth = 0;
    var parent = account.parentCode;
    final seen = <String>{account.code};
    while (parent.isNotEmpty && byCode.containsKey(parent) && depth < 6) {
      if (!seen.add(parent)) break;
      depth++;
      parent = byCode[parent]!.parentCode;
    }
    return depth;
  }

  bool _isDescendantOf(
    AccountInfo account,
    String ancestorCode,
    Map<String, AccountInfo> byCode,
  ) {
    var parent = account.parentCode;
    final seen = <String>{};
    while (parent.isNotEmpty && seen.add(parent)) {
      if (parent == ancestorCode) return true;
      parent = byCode[parent]?.parentCode ?? '';
    }
    return false;
  }

  Widget _accountsTab() {
    final accounts = widget.db.accounts();
    if (accounts.isEmpty) {
      return const EmptyState(
        'لا توجد حسابات بعد',
        icon: Icons.account_tree_outlined,
      );
    }
    final byCode = {for (final a in accounts) a.code: a};
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 88),
      itemCount: accounts.length,
      itemBuilder: (context, i) {
        final a = accounts[i];
        // Group balances roll up their descendants; leaf balances are their own.
        final balance = a.isGroup
            ? accounts
                  .where(
                    (x) =>
                        x.code == a.code || _isDescendantOf(x, a.code, byCode),
                  )
                  .fold<int>(0, (s, x) => s + x.balanceMinor)
            : a.balanceMinor;
        final depth = _depthOf(a, byCode);
        return ListTile(
          contentPadding: EdgeInsetsDirectional.only(
            start: 16 + depth * 24.0,
            end: 16,
          ),
          leading: Icon(
            a.isGroup
                ? Icons.folder_outlined
                : Icons.account_balance_wallet_outlined,
            color: a.isGroup ? Theme.of(context).colorScheme.primary : null,
          ),
          title: Text(
            '${a.code}  ${a.nameAr}',
            style: TextStyle(
              fontWeight: a.isGroup ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          subtitle: Text(
            a.isGroup ? 'مجموعة • ${a.typeLabelAr}' : a.typeLabelAr,
          ),
          trailing: Text(
            balance == 0
                ? money(0)
                : '${money(balance.abs())} ${balance > 0 ? 'مدين' : 'دائن'}',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: balance == 0
                  ? null
                  : balance > 0
                  ? Colors.green.shade700
                  : Colors.red.shade700,
            ),
          ),
        );
      },
    );
  }

  Future<void> _addAccountDialog() async {
    final accounts = widget.db.accounts(withBalances: false);
    final codeController = TextEditingController();
    final nameController = TextEditingController();
    var type = 'asset';
    var parentCode = '';
    String? error;
    const types = <String, String>{
      'asset': 'أصول',
      'liability': 'خصوم',
      'equity': 'حقوق ملكية',
      'revenue': 'إيرادات',
      'expense': 'مصروفات',
    };
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('حساب جديد'),
          content: _dialogBody([
            _textField(
              codeController,
              'رمز الحساب',
              icon: Icons.tag_outlined,
              hint: 'مثال: 1150',
              keyboardType: TextInputType.number,
            ),
            _gap,
            _textField(nameController, 'اسم الحساب', icon: Icons.label_outline),
            _gap,
            _dropdown<String>(
              label: 'نوع الحساب',
              icon: Icons.category_outlined,
              value: type,
              items: [
                for (final e in types.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setDialogState(() => type = v ?? type),
            ),
            _gap,
            _dropdown<String>(
              label: 'الحساب الأب',
              icon: Icons.account_tree_outlined,
              value: parentCode,
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('بدون أب (رئيسي)'),
                ),
                for (final a in accounts)
                  DropdownMenuItem(
                    value: a.code,
                    child: Text('${a.code}  ${a.nameAr}'),
                  ),
              ],
              onChanged: (v) => setDialogState(() {
                parentCode = v ?? '';
                // Inherit the parent's type; the user can still change it.
                final parent = accounts
                    .where((a) => a.code == parentCode)
                    .firstOrNull;
                if (parent != null) type = parent.type;
              }),
            ),
            _errorText(error),
          ]),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                try {
                  widget.db.addAccount(
                    code: codeController.text,
                    nameAr: nameController.text,
                    type: type,
                    parentCode: parentCode,
                  );
                  Navigator.pop(ctx, true);
                } catch (e) {
                  setDialogState(() => error = _errorMessage(e));
                }
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    codeController.dispose();
    nameController.dispose();
    if (saved == true && mounted) {
      _refresh();
      showOk(context, 'تمت إضافة الحساب');
    }
  }

  // ---- parties ------------------------------------------------------------

  String _balanceLabel(int balanceMinor) {
    if (balanceMinor == 0) return 'متوازن';
    final debitLabel = widget.db.setting('debit_label', 'عليكم');
    final creditLabel = widget.db.setting('credit_label', 'لكم');
    return balanceMinor > 0
        ? '${money(balanceMinor)} $debitLabel'
        : '${money(-balanceMinor)} $creditLabel';
  }

  Widget _partiesTab() {
    var parties = widget.db.parties();
    if (_partyKind != null) {
      parties = parties
          .where((p) => p.kind == _partyKind || p.kind == 'both')
          .toList();
    }
    parties = parties
        .where(
          (p) => _matchesAnyWord(
            '${p.name} ${p.phone} ${p.address}',
            _partySearch,
          ),
        )
        .toList();
    return Column(
      children: [
        SearchField(
          hint: 'بحث بالاسم أو الهاتف أو العنوان',
          onChanged: (v) => setState(() => _partySearch = v),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              for (final (value, label) in <(String?, String)>[
                (null, 'الكل'),
                ('customer', 'عملاء'),
                ('supplier', 'موردون'),
              ])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    label: Text(label),
                    selected: _partyKind == value,
                    onSelected: (_) => setState(() => _partyKind = value),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: parties.isEmpty
              ? const EmptyState(
                  'لا يوجد عملاء أو موردون مطابقون',
                  icon: Icons.people_outline,
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: parties.length,
                  itemBuilder: (context, i) {
                    final p = parties[i];
                    final overLimit =
                        p.creditLimitMinor > 0 &&
                        p.balanceMinor > p.creditLimitMinor;
                    return ListTile(
                      leading: CircleAvatar(
                        child: Icon(
                          p.kind == 'supplier'
                              ? Icons.local_shipping_outlined
                              : Icons.person_outline,
                        ),
                      ),
                      title: Text(p.name),
                      subtitle: Text(
                        [
                          p.kindLabelAr,
                          if (p.phone.isNotEmpty) p.phone,
                          if (p.creditLimitMinor > 0)
                            'حد الائتمان ${money(p.creditLimitMinor)}',
                          if (overLimit) 'تجاوز حد الائتمان',
                        ].join(' • '),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (overLimit)
                            const Icon(
                              Icons.warning_amber_outlined,
                              color: Colors.red,
                            ),
                          const SizedBox(width: 4),
                          Text(
                            _balanceLabel(p.balanceMinor),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: p.balanceMinor > 0
                                  ? Colors.red.shade700
                                  : p.balanceMinor < 0
                                  ? Colors.green.shade700
                                  : null,
                            ),
                          ),
                          PopupMenuButton<String>(
                            onSelected: (action) {
                              if (action == 'edit') _partyDialog(party: p);
                              if (action == 'delete') _deleteParty(p);
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'edit',
                                child: Text('تعديل'),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('حذف'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      onTap: () => _partyDialog(party: p),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _partyDialog({Party? party}) async {
    final isNew = party == null;
    final nameController = TextEditingController(text: party?.name ?? '');
    final phoneController = TextEditingController(text: party?.phone ?? '');
    final addressController = TextEditingController(text: party?.address ?? '');
    final creditController = TextEditingController(
      text: party == null || party.creditLimitMinor == 0
          ? ''
          : formatMinor(party.creditLimitMinor),
    );
    final openingController = TextEditingController();
    var kind = party?.kind ?? 'customer';
    String? error;
    const kinds = <String, String>{
      'customer': 'عميل',
      'supplier': 'مورد',
      'both': 'عميل ومورد',
    };
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(isNew ? 'طرف جديد' : 'تعديل طرف'),
          content: _dialogBody([
            _dropdown<String>(
              label: 'النوع',
              icon: Icons.people_outline,
              value: kind,
              items: [
                for (final e in kinds.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setDialogState(() => kind = v ?? kind),
            ),
            _gap,
            _textField(nameController, 'الاسم', icon: Icons.person_outline),
            _gap,
            _textField(
              phoneController,
              'الهاتف',
              icon: Icons.phone_outlined,
              keyboardType: TextInputType.phone,
            ),
            _gap,
            _textField(
              addressController,
              'العنوان',
              icon: Icons.location_on_outlined,
            ),
            _gap,
            _numField(
              creditController,
              'حد الائتمان (اختياري)',
              icon: Icons.credit_card_outlined,
              hint: '0 = بلا حد',
            ),
            if (isNew) ...[
              _gap,
              _numField(
                openingController,
                'رصيد افتتاحي (اختياري)',
                icon: Icons.flag_outlined,
                hint: kind == 'supplier'
                    ? 'مبلغ مستحق له علينا'
                    : 'مبلغ مستحق لنا عليه',
              ),
            ],
            _errorText(error),
          ]),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final credit = _moneyOrZero(creditController.text);
                final opening = isNew
                    ? _moneyOrZero(openingController.text)
                    : 0;
                if (nameController.text.trim().isEmpty) {
                  setDialogState(() => error = 'الاسم مطلوب');
                  return;
                }
                if (credit == null || opening == null) {
                  setDialogState(
                    () => error = 'تحقق من حد الائتمان والرصيد الافتتاحي',
                  );
                  return;
                }
                try {
                  widget.db.saveParty(
                    id: party?.id,
                    kind: kind,
                    name: nameController.text,
                    phone: phoneController.text.trim(),
                    address: addressController.text.trim(),
                    creditLimitMinor: credit,
                    openingMinor: opening,
                  );
                  Navigator.pop(ctx, true);
                } catch (e) {
                  setDialogState(() => error = _errorMessage(e));
                }
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    nameController.dispose();
    phoneController.dispose();
    addressController.dispose();
    creditController.dispose();
    openingController.dispose();
    if (saved == true && mounted) {
      _refresh();
      showOk(context, isNew ? 'تمت إضافة الطرف' : 'تم حفظ التعديل');
    }
  }

  Future<void> _deleteParty(Party party) async {
    final ok = await confirmDialog(
      context,
      'حذف طرف',
      'حذف «${party.name}» نهائياً؟',
    );
    if (!ok || !mounted) return;
    try {
      widget.db.deleteParty(party.id);
      _refresh();
      showOk(context, 'تم حذف الطرف');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  // ---- vouchers (owned by documents.dart) ---------------------------------

  Widget _vouchersTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.receipt_long_outlined, size: 32),
                  title: Text(
                    'سندات القبض والصرف',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    'قبض من عميل أو صرف لمورد أو مصروف، وترحيل فوري إلى القيود',
                  ),
                ),
                _gap,
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => VouchersScreen(
                                db: widget.db,
                                kind: 'receipt',
                              ),
                            ),
                          );
                          _refresh();
                        },
                        icon: const Icon(Icons.south_west_outlined),
                        label: const Text('سندات القبض'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => VouchersScreen(
                                db: widget.db,
                                kind: 'payment',
                              ),
                            ),
                          );
                          _refresh();
                        },
                        icon: const Icon(Icons.north_east_outlined),
                        label: const Text('سندات الصرف'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ---- journals -----------------------------------------------------------

  String _sourceLabel(String sourceType) => switch (sourceType) {
    'manual' => 'قيد يدوي',
    'document' => 'مستند',
    'voucher' => 'سند',
    'opening_party' => 'رصيد افتتاحي طرف',
    'opening_stock' => 'مخزون افتتاحي',
    'reversal' => 'قيد عكسي',
    _ => sourceType,
  };

  String _journalStatusLabel(String status) => switch (status) {
    'posted' => 'مرحّل',
    'reversed' => 'معكوس',
    _ => status,
  };

  Widget _journalsTab() {
    final journals = widget.db.journals();
    if (journals.isEmpty) {
      return const EmptyState(
        'لا توجد قيود يومية بعد',
        icon: Icons.menu_book_outlined,
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 88),
      itemCount: journals.length,
      itemBuilder: (context, i) {
        final j = journals[i];
        final canReverse = j.sourceType == 'manual' && j.status == 'posted';
        return ListTile(
          leading: const Icon(Icons.menu_book_outlined),
          title: Text(
            '${j.number}  ${j.memo.isEmpty ? _sourceLabel(j.sourceType) : j.memo}',
          ),
          subtitle: Text('${j.date} • ${_sourceLabel(j.sourceType)}'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    money(j.totalMinor),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  statusChip(j.status, _journalStatusLabel(j.status)),
                ],
              ),
              if (canReverse)
                PopupMenuButton<String>(
                  onSelected: (action) {
                    if (action == 'reverse') _reverseJournal(j);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'reverse', child: Text('عكس القيد')),
                  ],
                ),
            ],
          ),
          onTap: () => _journalLinesDialog(j),
        );
      },
    );
  }

  Future<void> _journalLinesDialog(JournalRecord journal) async {
    final lines = widget.db.journalLines(journal.id);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('قيد ${journal.number}'),
        content: _dialogBody([
          Text(
            '${journal.date} • ${_sourceLabel(journal.sourceType)}'
            '${journal.memo.isEmpty ? '' : ' • ${journal.memo}'}',
          ),
          _gap,
          if (lines.isEmpty)
            const Text('لا توجد سطور لهذا القيد')
          else
            for (final l in lines)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text('${l.accountCode}  ${l.accountName}'),
                subtitle: (l.partyName.isEmpty && l.memo.isEmpty)
                    ? null
                    : Text(
                        [
                          l.partyName,
                          l.memo,
                        ].where((s) => s.isNotEmpty).join(' • '),
                      ),
                trailing: Text(
                  l.debitMinor > 0
                      ? '${money(l.debitMinor)} مدين'
                      : '${money(l.creditMinor)} دائن',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: l.debitMinor > 0
                        ? Colors.green.shade700
                        : Colors.red.shade700,
                  ),
                ),
              ),
          const Divider(),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'الإجمالي',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(
                money(journal.totalMinor),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ]),
        actions: [
          if (journal.sourceType == 'manual' && journal.status == 'posted')
            TextButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _reverseJournal(journal);
              },
              icon: const Icon(Icons.undo_outlined),
              label: const Text('عكس القيد'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  Future<void> _reverseJournal(JournalRecord journal) async {
    final ok = await confirmDialog(
      context,
      'عكس قيد',
      'عكس القيد ${journal.number} بمبلغ ${money(journal.totalMinor)}؟ سيُنشأ قيد عكسي ويبقى الأصل في السجل.',
    );
    if (!ok || !mounted) return;
    try {
      widget.db.reverseJournal(journal.id);
      _refresh();
      showOk(context, 'تم عكس القيد');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _manualJournalDialog() async {
    final accounts = widget.db
        .accounts(withBalances: false)
        .where((a) => !a.isGroup)
        .toList();
    if (accounts.length < 2) {
      showError(context, StateError('أضف حسابين على الأقل أولاً'));
      return;
    }
    String pick(String preferred, String fallback) =>
        accounts.any((a) => a.code == preferred) ? preferred : fallback;
    var debitCode = pick(Acc.cash, accounts.first.code);
    var creditCode = pick(Acc.operatingExpense, accounts.last.code);
    if (creditCode == debitCode) {
      creditCode = accounts.firstWhere((a) => a.code != debitCode).code;
    }
    var date = todayLabel();
    final amountController = TextEditingController();
    final memoController = TextEditingController();
    String? error;
    List<DropdownMenuItem<String>> accountItems() => [
      for (final a in accounts)
        DropdownMenuItem(value: a.code, child: Text('${a.code}  ${a.nameAr}')),
    ];
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('قيد يدوي'),
          content: _dialogBody([
            DateField(
              label: 'التاريخ',
              value: date,
              onChanged: (v) => setDialogState(() => date = v),
            ),
            _gap,
            _dropdown<String>(
              label: 'حساب مدين (من)',
              icon: Icons.arrow_downward_outlined,
              value: debitCode,
              items: accountItems(),
              onChanged: (v) =>
                  setDialogState(() => debitCode = v ?? debitCode),
            ),
            _gap,
            _dropdown<String>(
              label: 'حساب دائن (إلى)',
              icon: Icons.arrow_upward_outlined,
              value: creditCode,
              items: accountItems(),
              onChanged: (v) =>
                  setDialogState(() => creditCode = v ?? creditCode),
            ),
            _gap,
            _numField(
              amountController,
              'المبلغ',
              icon: Icons.payments_outlined,
            ),
            _gap,
            _textField(memoController, 'البيان', icon: Icons.notes_outlined),
            _errorText(error),
          ]),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final amount = _moneyOrZero(amountController.text);
                if (amount == null || amount <= 0) {
                  setDialogState(() => error = 'أدخل مبلغاً أكبر من صفر');
                  return;
                }
                if (debitCode == creditCode) {
                  setDialogState(
                    () => error = 'حساب المدين والدائن لا يكونان نفس الحساب',
                  );
                  return;
                }
                try {
                  widget.db.addManualJournal(
                    date: date,
                    debitAccountCode: debitCode,
                    creditAccountCode: creditCode,
                    amountMinor: amount,
                    memo: memoController.text.trim(),
                  );
                  Navigator.pop(ctx, true);
                } catch (e) {
                  setDialogState(() => error = _errorMessage(e));
                }
              },
              child: const Text('ترحيل القيد'),
            ),
          ],
        ),
      ),
    );
    amountController.dispose();
    memoController.dispose();
    if (saved == true && mounted) {
      _refresh();
      showOk(context, 'تم ترحيل القيد اليدوي');
    }
  }
}

String _errorMessage(Object error) => error is StateError
    ? error.message
    : error is ArgumentError
    ? '${error.message}'
    : '$error';

// ---------------------------------------------------------------------------
// Inventory: items, warehouses, groups, opening stock, valuation.
// ---------------------------------------------------------------------------

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key, required this.db});
  final AlWafiDb db;

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  String _itemSearch = '';

  // Opening-stock form state.
  String? _openingItemId;
  String? _openingWarehouseId;
  String _openingDate = todayLabel();
  final _openingQtyController = TextEditingController();
  final _openingCostController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 5, vsync: this)
      ..addListener(() {
        if (mounted) setState(() {});
      });
  }

  @override
  void dispose() {
    _tabs.dispose();
    _openingQtyController.dispose();
    _openingCostController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المخزون'),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabs: const [
            Tab(icon: Icon(Icons.inventory_2_outlined), text: 'الأصناف'),
            Tab(icon: Icon(Icons.warehouse_outlined), text: 'المخازن'),
            Tab(icon: Icon(Icons.category_outlined), text: 'المجموعات'),
            Tab(icon: Icon(Icons.flag_outlined), text: 'مخزون افتتاحي'),
            Tab(icon: Icon(Icons.assessment_outlined), text: 'تقييم المخزون'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _itemsTab(),
          _warehousesTab(),
          _groupsTab(),
          _openingStockTab(),
          _valuationTab(),
        ],
      ),
      floatingActionButton: switch (_tabs.index) {
        0 => FloatingActionButton.extended(
          onPressed: () => _itemDialog(),
          icon: const Icon(Icons.add),
          label: const Text('صنف جديد'),
        ),
        1 => FloatingActionButton.extended(
          onPressed: _addWarehouse,
          icon: const Icon(Icons.add),
          label: const Text('مخزن جديد'),
        ),
        2 => FloatingActionButton.extended(
          onPressed: _addGroup,
          icon: const Icon(Icons.add),
          label: const Text('مجموعة جديدة'),
        ),
        _ => null,
      },
    );
  }

  // ---- items --------------------------------------------------------------

  Widget _itemsTab() {
    final items = widget.db
        .items(limit: 1000)
        .where(
          (i) => _matchesAnyWord(
            '${i.name} ${i.barcode} ${i.groupName}',
            _itemSearch,
          ),
        )
        .toList();
    return Column(
      children: [
        SearchField(
          hint: 'بحث بأي كلمة من الاسم أو الباركود أو المجموعة',
          onChanged: (v) => setState(() => _itemSearch = v),
        ),
        Expanded(
          child: items.isEmpty
              ? const EmptyState(
                  'لا توجد أصناف مطابقة',
                  icon: Icons.inventory_2_outlined,
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final item = items[i];
                    final low =
                        item.minQtyMilli > 0 &&
                        item.qtyMilli <= item.minQtyMilli;
                    return ListTile(
                      leading: Icon(
                        low
                            ? Icons.warning_amber_outlined
                            : Icons.inventory_2_outlined,
                        color: low ? Colors.red : null,
                      ),
                      title: Text(item.name),
                      subtitle: Text(
                        [
                          if (item.groupName.isNotEmpty) item.groupName,
                          if (item.barcode.isNotEmpty) 'باركود ${item.barcode}',
                          'بيع ${money(item.salePriceMinor)}',
                          'جملة ${money(item.wholesalePriceMinor)}',
                          'شراء ${money(item.purchasePriceMinor)}',
                          'متوسط تكلفة ${money(item.avgCostMinor)}',
                          if (low)
                            'تنبيه: بلغ الحد الأدنى ${formatQtyMilli(item.minQtyMilli)}',
                        ].join(' • '),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '${formatQtyMilli(item.qtyMilli)} ${item.unitName}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: low ? Colors.red.shade700 : null,
                                ),
                              ),
                              const Text(
                                'الكمية',
                                style: TextStyle(fontSize: 11),
                              ),
                            ],
                          ),
                          PopupMenuButton<String>(
                            onSelected: (action) {
                              if (action == 'edit') _itemDialog(item: item);
                              if (action == 'delete') _deleteItem(item);
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'edit',
                                child: Text('تعديل'),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('حذف'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      onTap: () => _itemDialog(item: item),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _itemDialog({ItemInfo? item}) async {
    final isNew = item == null;
    var groups = widget.db.itemGroups();
    String? groupId = item?.groupId;
    if (groupId != null && !groups.any((g) => g.id == groupId)) {
      groupId = null;
    }
    final nameController = TextEditingController(text: item?.name ?? '');
    final barcodeController = TextEditingController(text: item?.barcode ?? '');
    final unitController = TextEditingController(text: item?.unitName ?? 'حبة');
    String priceText(int minor) => minor == 0 ? '' : formatMinor(minor);
    final saleController = TextEditingController(
      text: priceText(item?.salePriceMinor ?? 0),
    );
    final wholesaleController = TextEditingController(
      text: priceText(item?.wholesalePriceMinor ?? 0),
    );
    final purchaseController = TextEditingController(
      text: priceText(item?.purchasePriceMinor ?? 0),
    );
    final minQtyController = TextEditingController(
      text: item == null || item.minQtyMilli == 0
          ? ''
          : formatQtyMilli(item.minQtyMilli),
    );
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(isNew ? 'صنف جديد' : 'تعديل صنف'),
          content: _dialogBody([
            _textField(
              nameController,
              'اسم الصنف',
              icon: Icons.inventory_2_outlined,
            ),
            _gap,
            _textField(
              barcodeController,
              'الباركود (اختياري)',
              icon: Icons.qr_code_2_outlined,
            ),
            _gap,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _dropdown<String?>(
                    label: 'المجموعة',
                    icon: Icons.category_outlined,
                    value: groupId,
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('بدون مجموعة'),
                      ),
                      for (final g in groups)
                        DropdownMenuItem<String?>(
                          value: g.id,
                          child: Text(g.name),
                        ),
                    ],
                    onChanged: (v) => setDialogState(() => groupId = v),
                  ),
                ),
                IconButton(
                  tooltip: 'مجموعة جديدة',
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: () async {
                    final name = await _askName(
                      ctx,
                      'مجموعة جديدة',
                      'اسم المجموعة',
                    );
                    if (name == null) return;
                    try {
                      final id = widget.db.saveItemGroup(name);
                      setDialogState(() {
                        groups = widget.db.itemGroups();
                        groupId = id;
                      });
                    } catch (e) {
                      setDialogState(() => error = _errorMessage(e));
                    }
                  },
                ),
              ],
            ),
            _gap,
            _textField(
              unitController,
              'الوحدة',
              icon: Icons.straighten_outlined,
              hint: 'حبة، كرتون، كيلو…',
            ),
            _gap,
            _numField(saleController, 'سعر البيع', icon: Icons.sell_outlined),
            _gap,
            _numField(
              wholesaleController,
              'سعر الجملة',
              icon: Icons.storefront_outlined,
            ),
            _gap,
            _numField(
              purchaseController,
              'سعر الشراء',
              icon: Icons.shopping_cart_outlined,
            ),
            _gap,
            _numField(
              minQtyController,
              'الحد الأدنى للكمية (تنبيه)',
              icon: Icons.notifications_outlined,
              hint: '0 = بلا تنبيه',
            ),
            _errorText(error),
          ]),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final sale = _moneyOrZero(saleController.text);
                final wholesale = _moneyOrZero(wholesaleController.text);
                final purchase = _moneyOrZero(purchaseController.text);
                final minQty = _qtyOrZero(minQtyController.text);
                if (nameController.text.trim().isEmpty) {
                  setDialogState(() => error = 'اسم الصنف مطلوب');
                  return;
                }
                if (sale == null ||
                    wholesale == null ||
                    purchase == null ||
                    minQty == null) {
                  setDialogState(() => error = 'تحقق من الأسعار والحد الأدنى');
                  return;
                }
                try {
                  widget.db.saveItem(
                    id: item?.id,
                    name: nameController.text,
                    barcode: barcodeController.text,
                    groupId: groupId,
                    unitName: unitController.text.trim().isEmpty
                        ? 'حبة'
                        : unitController.text.trim(),
                    salePriceMinor: sale,
                    wholesalePriceMinor: wholesale,
                    purchasePriceMinor: purchase,
                    minQtyMilli: minQty,
                  );
                  Navigator.pop(ctx, true);
                } catch (e) {
                  setDialogState(() => error = _errorMessage(e));
                }
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    nameController.dispose();
    barcodeController.dispose();
    unitController.dispose();
    saleController.dispose();
    wholesaleController.dispose();
    purchaseController.dispose();
    minQtyController.dispose();
    if (saved == true && mounted) {
      _refresh();
      showOk(context, isNew ? 'تمت إضافة الصنف' : 'تم حفظ التعديل');
    }
  }

  Future<void> _deleteItem(ItemInfo item) async {
    final ok = await confirmDialog(
      context,
      'حذف صنف',
      'حذف «${item.name}» نهائياً؟',
    );
    if (!ok || !mounted) return;
    try {
      widget.db.deleteItem(item.id);
      if (_openingItemId == item.id) _openingItemId = null;
      _refresh();
      showOk(context, 'تم حذف الصنف');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  // ---- warehouses & groups --------------------------------------------------

  Widget _warehousesTab() {
    final warehouses = widget.db.warehouses();
    if (warehouses.isEmpty) {
      return const EmptyState(
        'لا توجد مخازن بعد',
        icon: Icons.warehouse_outlined,
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 88),
      itemCount: warehouses.length,
      itemBuilder: (context, i) => ListTile(
        leading: const Icon(Icons.warehouse_outlined),
        title: Text(warehouses[i].name),
      ),
    );
  }

  Future<void> _addWarehouse() async {
    final name = await _askName(context, 'مخزن جديد', 'اسم المخزن');
    if (name == null || !mounted) return;
    try {
      widget.db.saveWarehouse(name);
      _refresh();
      showOk(context, 'تمت إضافة المخزن');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Widget _groupsTab() {
    final groups = widget.db.itemGroups();
    if (groups.isEmpty) {
      return const EmptyState(
        'لا توجد مجموعات أصناف بعد',
        icon: Icons.category_outlined,
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 88),
      itemCount: groups.length,
      itemBuilder: (context, i) => ListTile(
        leading: const Icon(Icons.category_outlined),
        title: Text(groups[i].name),
      ),
    );
  }

  Future<void> _addGroup() async {
    final name = await _askName(context, 'مجموعة جديدة', 'اسم المجموعة');
    if (name == null || !mounted) return;
    try {
      widget.db.saveItemGroup(name);
      _refresh();
      showOk(context, 'تمت إضافة المجموعة');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  // ---- opening stock --------------------------------------------------------

  Widget _openingStockTab() {
    final items = widget.db.items(limit: 1000);
    final warehouses = widget.db.warehouses();
    if (items.isEmpty || warehouses.isEmpty) {
      return const EmptyState(
        'أضف صنفاً واحداً ومخزناً واحداً على الأقل قبل إدخال مخزون افتتاحي',
        icon: Icons.flag_outlined,
      );
    }
    if (_openingItemId == null || !items.any((i) => i.id == _openingItemId)) {
      _openingItemId = items.first.id;
    }
    if (_openingWarehouseId == null ||
        !warehouses.any((w) => w.id == _openingWarehouseId)) {
      _openingWarehouseId = warehouses.first.id;
    }
    final selectedItem = items.firstWhere((i) => i.id == _openingItemId);
    final qty = _qtyOrZero(_openingQtyController.text) ?? 0;
    final cost = _moneyOrZero(_openingCostController.text) ?? 0;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SectionTitle('إدخال مخزون افتتاحي'),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'تُضاف الكمية إلى المخزن وتُقيّد قيمتها مديناً على المخزون مقابل الأرصدة الافتتاحية.',
          ),
        ),
        const SizedBox(height: 16),
        _dropdown<String>(
          label: 'الصنف',
          icon: Icons.inventory_2_outlined,
          value: _openingItemId,
          items: [
            for (final i in items)
              DropdownMenuItem(
                value: i.id,
                child: Text(
                  '${i.name} (المتوفر ${formatQtyMilli(i.qtyMilli)} ${i.unitName})',
                ),
              ),
          ],
          onChanged: (v) => setState(() {
            _openingItemId = v;
            final item = items.where((i) => i.id == v).firstOrNull;
            if (item != null) {
              final suggested = item.purchasePriceMinor > 0
                  ? item.purchasePriceMinor
                  : item.avgCostMinor;
              _openingCostController.text = suggested == 0
                  ? ''
                  : formatMinor(suggested);
            }
          }),
        ),
        _gap,
        _dropdown<String>(
          label: 'المخزن',
          icon: Icons.warehouse_outlined,
          value: _openingWarehouseId,
          items: [
            for (final w in warehouses)
              DropdownMenuItem(value: w.id, child: Text(w.name)),
          ],
          onChanged: (v) => setState(() => _openingWarehouseId = v),
        ),
        _gap,
        DateField(
          label: 'التاريخ',
          value: _openingDate,
          onChanged: (v) => setState(() => _openingDate = v),
        ),
        _gap,
        TextField(
          controller: _openingQtyController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: fieldDeco(
            'الكمية (${selectedItem.unitName})',
            icon: Icons.numbers_outlined,
          ),
          onChanged: (_) => setState(() {}),
        ),
        _gap,
        TextField(
          controller: _openingCostController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: fieldDeco('تكلفة الوحدة', icon: Icons.payments_outlined),
          onChanged: (_) => setState(() {}),
        ),
        _gap,
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'قيمة الإدخال',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              money(lineTotalMinor(qty, cost)),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _submitOpeningStock,
          icon: const Icon(Icons.flag_outlined),
          label: const Text('إضافة المخزون الافتتاحي'),
        ),
      ],
    );
  }

  Future<void> _submitOpeningStock() async {
    final itemId = _openingItemId;
    final warehouseId = _openingWarehouseId;
    final qty = _qtyOrZero(_openingQtyController.text);
    final cost = _moneyOrZero(_openingCostController.text);
    if (itemId == null || warehouseId == null) {
      showError(context, StateError('اختر الصنف والمخزن'));
      return;
    }
    if (qty == null || qty <= 0) {
      showError(context, StateError('أدخل كمية أكبر من صفر'));
      return;
    }
    if (cost == null) {
      showError(context, StateError('أدخل تكلفة وحدة صحيحة'));
      return;
    }
    final item = widget.db
        .items(limit: 1000)
        .where((i) => i.id == itemId)
        .firstOrNull;
    final ok = await confirmDialog(
      context,
      'مخزون افتتاحي',
      'إضافة ${formatQtyMilli(qty)} ${item?.unitName ?? ''} من «${item?.name ?? ''}» '
          'بتكلفة وحدة ${money(cost)} (القيمة ${money(lineTotalMinor(qty, cost))})؟',
    );
    if (!ok || !mounted) return;
    try {
      widget.db.addOpeningStock(
        itemId: itemId,
        warehouseId: warehouseId,
        qtyMilli: qty,
        unitCostMinor: cost,
        date: _openingDate,
      );
      _openingQtyController.clear();
      _refresh();
      showOk(context, 'تمت إضافة المخزون الافتتاحي');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  // ---- valuation --------------------------------------------------------------

  Widget _valuationTab() {
    final rows = widget.db.inventoryValuation();
    if (rows.isEmpty) {
      return const EmptyState(
        'لا يوجد مخزون لتقييمه بعد',
        icon: Icons.assessment_outlined,
      );
    }
    final total = rows.fold<int>(0, (s, r) => s + r.balanceMinor);
    return Column(
      children: [
        Card(
          margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: ListTile(
            leading: const Icon(Icons.assessment_outlined, size: 32),
            title: const Text('إجمالي قيمة المخزون (بمتوسط التكلفة)'),
            trailing: Text(
              money(total),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final r = rows[i];
              final low = r.subLabel.contains('تنبيه حد أدنى');
              return ListTile(
                leading: Icon(
                  low
                      ? Icons.warning_amber_outlined
                      : Icons.inventory_2_outlined,
                  color: low ? Colors.red : null,
                ),
                title: Text(r.label),
                subtitle: Text(r.subLabel),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      money(r.balanceMinor),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'الكمية ${formatQtyMilli(r.qtyMilli)}',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
