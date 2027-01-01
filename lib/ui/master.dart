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

int? _intOrZero(String input) {
  if (input.trim().isEmpty) return 0;
  final v = int.tryParse(input.trim());
  return (v == null || v < 0) ? null : v;
}

String _priceText(int minor) => minor == 0 ? '' : formatMinor(minor);

Widget _switchTile(
  String title,
  bool value,
  ValueChanged<bool> onChanged, {
  String? subtitle,
}) {
  return SwitchListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle),
    value: value,
    onChanged: onChanged,
  );
}

Widget _stoppedChip() => Chip(
  label: const Text('موقوف', style: TextStyle(fontSize: 11, color: Colors.red)),
  side: const BorderSide(color: Colors.red),
  visualDensity: VisualDensity.compact,
  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
);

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
  String _accountSearch = '';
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
          label: const Text('قيد جديد'),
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
    final all = widget.db.accounts();
    final accounts = all
        .where(
          (a) => _matchesAnyWord(
            '${a.nameAr} ${a.code} ${a.manualNo} ${a.phone}',
            _accountSearch,
          ),
        )
        .toList();
    final byCode = {for (final a in all) a.code: a};
    return Column(
      children: [
        SearchField(
          hint: 'بحث بالاسم أو الرقم أو الرقم اليدوي أو الهاتف',
          onChanged: (v) => setState(() => _accountSearch = v),
        ),
        Expanded(
          child: accounts.isEmpty
              ? const EmptyState(
                  'لا توجد حسابات مطابقة',
                  icon: Icons.account_tree_outlined,
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: accounts.length,
                  itemBuilder: (context, i) {
                    final a = accounts[i];
                    // Group balances roll up their descendants.
                    final balance = a.isGroup
                        ? all
                              .where(
                                (x) =>
                                    x.code == a.code ||
                                    _isDescendantOf(x, a.code, byCode),
                              )
                              .fold<int>(0, (sum, x) => sum + x.balanceMinor)
                        : a.balanceMinor;
                    final byLevel = a.level > 1 ? a.level - 1 : 0;
                    final byParent = _depthOf(a, byCode);
                    final depth = byLevel > byParent ? byLevel : byParent;
                    return ListTile(
                      contentPadding: EdgeInsetsDirectional.only(
                        start: 16 + depth * 24.0,
                        end: 16,
                      ),
                      leading: Icon(
                        a.isGroup
                            ? Icons.folder_outlined
                            : Icons.account_balance_wallet_outlined,
                        color: a.isGroup
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
                      title: Text(
                        '${a.code}  ${a.nameAr}',
                        style: TextStyle(
                          fontWeight: a.isGroup
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: a.isStopped ? Colors.grey : null,
                        ),
                      ),
                      subtitle: Text(
                        [
                          if (a.isGroup) 'مجموعة',
                          a.typeLabelAr,
                          if (a.manualNo.isNotEmpty) 'يدوي ${a.manualNo}',
                          if (a.rank > 0) 'رتبة ${a.rank}',
                          if (a.phone.isNotEmpty) a.phone,
                          if (a.linkedType.isNotEmpty) a.linkedType,
                          if (a.branchName.isNotEmpty) a.branchName,
                          if (a.groupName.isNotEmpty) a.groupName,
                        ].join(' • '),
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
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
                          if (a.isStopped) _stoppedChip(),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _addAccountDialog() async {
    final accounts = widget.db.accounts(withBalances: false);
    final codeController = TextEditingController();
    final nameController = TextEditingController();
    final manualNoController = TextEditingController();
    final rankController = TextEditingController();
    final branchController = TextEditingController();
    final groupController = TextEditingController();
    final phoneController = TextEditingController();
    final addressController = TextEditingController();
    final minBalanceController = TextEditingController();
    final maxBalanceController = TextEditingController();
    final notesController = TextEditingController();
    final controllers = [
      codeController,
      nameController,
      manualNoController,
      rankController,
      branchController,
      groupController,
      phoneController,
      addressController,
      minBalanceController,
      maxBalanceController,
      notesController,
    ];
    var type = 'asset';
    var parentCode = '';
    var isGroup = false;
    var isStopped = false;
    var pricingLevel = '';
    var linkedType = '';
    String? error;
    const types = <String, String>{
      'asset': 'أصول',
      'liability': 'خصوم',
      'equity': 'حقوق ملكية',
      'revenue': 'إيرادات',
      'expense': 'مصروفات',
    };
    const pricingLevels = <String, String>{
      '': 'بدون مستوى تسعيرة',
      'sale': 'سعر البيع',
      'wholesale': 'سعر الجملة',
      'special': 'السعر الخاص',
      'min': 'أقل سعر بيع',
      'max': 'أعلى سعر بيع',
    };
    const linkedTypes = <String>[
      '',
      'عملاء',
      'موردون',
      'صناديق',
      'بنوك',
      'موظفون',
      'مندوبون',
      'مخزون',
      'وسيطة',
      'مصروفات',
      'إيرادات',
      'أصول',
      'أخرى',
      'شركات نقل',
    ];
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('حساب جديد'),
          content: _dialogBody([
            _dropdown<String>(
              label: 'الحساب الرئيسي',
              icon: Icons.account_tree_outlined,
              value: parentCode,
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('بدون رئيسي (حساب رئيسي)'),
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
            _gap,
            _textField(
              codeController,
              'رقم الحساب',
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
            _switchTile(
              'مجموعة (حساب رئيسي)',
              isGroup,
              (v) => setDialogState(() => isGroup = v),
              subtitle: isGroup
                  ? 'تُجمع أرصدة الحسابات الفرعية تحته'
                  : 'حساب فرعي تُرحَّل إليه القيود',
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('حقول إضافية'),
              childrenPadding: const EdgeInsets.only(bottom: 8),
              children: [
                _textField(
                  manualNoController,
                  'الرقم اليدوي',
                  icon: Icons.pin_outlined,
                  keyboardType: TextInputType.number,
                ),
                _gap,
                _textField(
                  rankController,
                  'الرتبة',
                  icon: Icons.sort_outlined,
                  keyboardType: TextInputType.number,
                ),
                _gap,
                _dropdown<String>(
                  label: 'مستوى التسعيرة',
                  icon: Icons.sell_outlined,
                  value: pricingLevel,
                  items: [
                    for (final e in pricingLevels.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => pricingLevel = v ?? ''),
                ),
                _gap,
                _dropdown<String>(
                  label: 'النوع المرتبط',
                  icon: Icons.link_outlined,
                  value: linkedType,
                  items: [
                    for (final t in linkedTypes)
                      DropdownMenuItem(
                        value: t,
                        child: Text(t.isEmpty ? 'بدون نوع مرتبط' : t),
                      ),
                  ],
                  onChanged: (v) => setDialogState(() => linkedType = v ?? ''),
                ),
                _gap,
                _textField(
                  branchController,
                  'الفرع',
                  icon: Icons.store_outlined,
                ),
                _gap,
                _textField(
                  groupController,
                  'المجموعة',
                  icon: Icons.group_work_outlined,
                ),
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
                  minBalanceController,
                  'الحد الأدنى للرصيد',
                  icon: Icons.arrow_downward_outlined,
                ),
                _gap,
                _numField(
                  maxBalanceController,
                  'الحد الأعلى للرصيد',
                  icon: Icons.arrow_upward_outlined,
                ),
                _gap,
                _textField(
                  notesController,
                  'ملاحظات',
                  icon: Icons.notes_outlined,
                ),
                _switchTile(
                  'إيقاف الحساب',
                  isStopped,
                  (v) => setDialogState(() => isStopped = v),
                ),
              ],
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
                final rank = _intOrZero(rankController.text);
                final minBalance = _moneyOrZero(minBalanceController.text);
                final maxBalance = _moneyOrZero(maxBalanceController.text);
                if (codeController.text.trim().isEmpty ||
                    nameController.text.trim().isEmpty) {
                  setDialogState(() => error = 'رقم الحساب واسمه مطلوبان');
                  return;
                }
                if (rank == null || minBalance == null || maxBalance == null) {
                  setDialogState(
                    () => error = 'تحقق من الرتبة والحد الأدنى والأعلى',
                  );
                  return;
                }
                if (minBalance > 0 &&
                    maxBalance > 0 &&
                    minBalance > maxBalance) {
                  setDialogState(
                    () => error = 'الحد الأدنى أكبر من الحد الأعلى',
                  );
                  return;
                }
                try {
                  widget.db.addAccount(
                    code: codeController.text,
                    nameAr: nameController.text,
                    type: type,
                    parentCode: parentCode,
                    isGroup: isGroup,
                    manualNo: manualNoController.text.trim(),
                    rank: rank,
                    pricingLevel: pricingLevel,
                    linkedType: linkedType,
                    branchName: branchController.text.trim(),
                    groupName: groupController.text.trim(),
                    phone: phoneController.text.trim(),
                    address: addressController.text.trim(),
                    minBalanceMinor: minBalance,
                    maxBalanceMinor: maxBalance,
                    notes: notesController.text.trim(),
                    isStopped: isStopped,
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
    for (final c in controllers) {
      c.dispose();
    }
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

  String _journalTypeLabel(String journalType) => switch (journalType) {
    'periodic' => 'قيد دوري',
    'currency_diff' => 'فروق عملة',
    _ => 'قيد يومية',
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
          subtitle: Text(
            [
              j.date,
              _sourceLabel(j.sourceType),
              _journalTypeLabel(j.journalType),
              if (j.costCenter.isNotEmpty) 'مركز ${j.costCenter}',
              if (j.branchName.isNotEmpty) j.branchName,
              if (j.referenceNo.isNotEmpty) 'مرجع ${j.referenceNo}',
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
            [
              journal.date,
              _sourceLabel(journal.sourceType),
              _journalTypeLabel(journal.journalType),
              if (journal.costCenter.isNotEmpty)
                'مركز تكلفة ${journal.costCenter}',
              if (journal.branchName.isNotEmpty) journal.branchName,
              if (journal.referenceNo.isNotEmpty) 'مرجع ${journal.referenceNo}',
              if (journal.memo.isNotEmpty) journal.memo,
            ].join(' • '),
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
        .where((a) => !a.isGroup && !a.isStopped)
        .toList();
    if (accounts.length < 2) {
      showError(context, StateError('أضف حسابين فرعيين على الأقل أولاً'));
      return;
    }
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => _JournalEntryScreen(db: widget.db)),
    );
    if (saved == true && mounted) {
      _refresh();
      showOk(context, 'تم ترحيل القيد');
    }
  }
}

String _errorMessage(Object error) => error is StateError
    ? error.message
    : error is ArgumentError
    ? '${error.message}'
    : '$error';

// ---------------------------------------------------------------------------
// Multi-line journal entry («عليكم» debit / «لكم» credit rows).
// ---------------------------------------------------------------------------

class _JournalLineRow {
  _JournalLineRow(this.accountCode);
  String? accountCode;
  final memoController = TextEditingController();
  final debitController = TextEditingController();
  final creditController = TextEditingController();

  int? get debit => _moneyOrZero(debitController.text);
  int? get credit => _moneyOrZero(creditController.text);
  bool get hasAmount => (debit ?? 0) > 0 || (credit ?? 0) > 0;
  bool get isValid =>
      debit != null &&
      credit != null &&
      !(debit! > 0 && credit! > 0) &&
      (!hasAmount || accountCode != null);

  void dispose() {
    memoController.dispose();
    debitController.dispose();
    creditController.dispose();
  }
}

class _JournalEntryScreen extends StatefulWidget {
  const _JournalEntryScreen({required this.db});
  final AlWafiDb db;

  @override
  State<_JournalEntryScreen> createState() => _JournalEntryScreenState();
}

class _JournalEntryScreenState extends State<_JournalEntryScreen> {
  late final List<AccountInfo> _accounts;
  late final List<_JournalLineRow> _lines;
  String _date = todayLabel();
  String _journalType = 'daily';
  final _costCenterController = TextEditingController();
  final _branchController = TextEditingController();
  final _referenceController = TextEditingController();
  final _memoController = TextEditingController();
  String? _error;

  String get _debitLabel => widget.db.setting('debit_label', 'عليكم');
  String get _creditLabel => widget.db.setting('credit_label', 'لكم');

  @override
  void initState() {
    super.initState();
    _accounts = widget.db
        .accounts(withBalances: false)
        .where((a) => !a.isGroup && !a.isStopped)
        .toList();
    String? pick(String preferred, int fallbackIndex) =>
        _accounts.any((a) => a.code == preferred)
        ? preferred
        : (_accounts.isEmpty ? null : _accounts[fallbackIndex].code);
    _lines = [
      _JournalLineRow(pick(Acc.operatingExpense, 0)),
      _JournalLineRow(pick(Acc.cash, _accounts.length - 1)),
    ];
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _costCenterController.dispose();
    _branchController.dispose();
    _referenceController.dispose();
    _memoController.dispose();
    super.dispose();
  }

  int get _totalDebit => _lines.fold(0, (sum, l) => sum + (l.debit ?? 0));
  int get _totalCredit => _lines.fold(0, (sum, l) => sum + (l.credit ?? 0));
  int get _effectiveLines => _lines.where((l) => l.hasAmount).length;
  bool get _balanced =>
      _totalDebit > 0 &&
      _totalDebit == _totalCredit &&
      _effectiveLines >= 2 &&
      _lines.every((l) => l.isValid);

  String _accountLabel(String? code) {
    final a = _accounts.where((x) => x.code == code).firstOrNull;
    return a == null ? 'اختر الحساب' : '${a.code}  ${a.nameAr}';
  }

  Future<void> _pickAccount(_JournalLineRow row) async {
    var search = '';
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final matches = _accounts
              .where(
                (a) => _matchesAnyWord(
                  '${a.nameAr} ${a.code} ${a.manualNo} ${a.phone}',
                  search,
                ),
              )
              .toList();
          return AlertDialog(
            title: const Text('اختر الحساب'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    autofocus: true,
                    onChanged: (v) => setDialogState(() => search = v),
                    decoration: fieldDeco(
                      'بحث بالاسم أو الرقم أو الهاتف',
                      icon: Icons.search,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: matches.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('لا توجد حسابات مطابقة'),
                          )
                        : ListView.builder(
                            shrinkWrap: true,
                            itemCount: matches.length,
                            itemBuilder: (_, i) {
                              final a = matches[i];
                              return ListTile(
                                dense: true,
                                title: Text('${a.code}  ${a.nameAr}'),
                                subtitle: Text(
                                  [
                                    a.typeLabelAr,
                                    if (a.manualNo.isNotEmpty)
                                      'يدوي ${a.manualNo}',
                                    if (a.phone.isNotEmpty) a.phone,
                                  ].join(' • '),
                                ),
                                onTap: () => Navigator.pop(ctx, a.code),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
            ],
          );
        },
      ),
    );
    if (picked != null && mounted) {
      setState(() => row.accountCode = picked);
    }
  }

  void _save() {
    if (!_balanced) {
      setState(
        () => _error =
            'القيد غير متوازن أو ناقص: تحقق من الحسابات والمبالغ في كل سطر',
      );
      return;
    }
    try {
      widget.db.addJournalLines(
        date: _date,
        lines: [
          for (final l in _lines.where((l) => l.hasAmount))
            JournalLineDraft(
              accountCode: l.accountCode!,
              debitMinor: l.debit ?? 0,
              creditMinor: l.credit ?? 0,
              memo: l.memoController.text.trim(),
            ),
        ],
        memo: _memoController.text.trim(),
        costCenter: _costCenterController.text.trim(),
        branchName: _branchController.text.trim(),
        referenceNo: _referenceController.text.trim(),
        journalType: _journalType,
      );
      Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = _errorMessage(e));
    }
  }

  Widget _lineCard(int index) {
    final row = _lines[index];
    final bothSides = (row.debit ?? 0) > 0 && (row.credit ?? 0) > 0;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => _pickAccount(row),
                    child: InputDecorator(
                      decoration: fieldDeco(
                        'الحساب',
                        icon: Icons.account_balance_wallet_outlined,
                      ),
                      child: Text(
                        _accountLabel(row.accountCode),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'حذف السطر',
                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                  onPressed: _lines.length <= 2
                      ? null
                      : () => setState(() {
                          _lines.removeAt(index).dispose();
                        }),
                ),
              ],
            ),
            _gap,
            _textField(
              row.memoController,
              'البيان',
              icon: Icons.notes_outlined,
            ),
            _gap,
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: row.debitController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: fieldDeco(
                      '$_debitLabel (مدين)',
                      icon: Icons.arrow_downward_outlined,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: row.creditController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: fieldDeco(
                      '$_creditLabel (دائن)',
                      icon: Icons.arrow_upward_outlined,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            if (bothSides)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'السطر الواحد مدين أو دائن، لا الاثنان معاً',
                  style: TextStyle(color: Colors.red),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final diff = _totalDebit - _totalCredit;
    return Scaffold(
      appBar: AppBar(title: const Text('قيد يومية جديد')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          DateField(
            label: 'التاريخ',
            value: _date,
            onChanged: (v) => setState(() => _date = v),
          ),
          _gap,
          _dropdown<String>(
            label: 'نوع القيد',
            icon: Icons.menu_book_outlined,
            value: _journalType,
            items: const [
              DropdownMenuItem(value: 'daily', child: Text('يومية')),
              DropdownMenuItem(value: 'periodic', child: Text('دوري')),
              DropdownMenuItem(
                value: 'currency_diff',
                child: Text('فروق عملة'),
              ),
            ],
            onChanged: (v) => setState(() => _journalType = v ?? 'daily'),
          ),
          _gap,
          _textField(
            _costCenterController,
            'مركز التكلفة',
            icon: Icons.pie_chart_outline,
          ),
          _gap,
          _textField(_branchController, 'الفرع', icon: Icons.store_outlined),
          _gap,
          _textField(_referenceController, 'المرجع', icon: Icons.tag_outlined),
          _gap,
          _textField(
            _memoController,
            'البيان العام',
            icon: Icons.notes_outlined,
          ),
          const SectionTitle('سطور القيد'),
          for (var i = 0; i < _lines.length; i++) _lineCard(i),
          OutlinedButton.icon(
            onPressed: () => setState(() => _lines.add(_JournalLineRow(null))),
            icon: const Icon(Icons.add),
            label: const Text('إضافة سطر'),
          ),
          _errorText(_error),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('إجمالي $_debitLabel: ${money(_totalDebit)}'),
                  Text('إجمالي $_creditLabel: ${money(_totalCredit)}'),
                  Text(
                    'الفرق: ${money(diff.abs())}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: diff == 0 && _totalDebit > 0
                          ? Colors.green.shade700
                          : Colors.red.shade700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _balanced ? _save : null,
                icon: const Icon(Icons.post_add_outlined),
                label: const Text('ترحيل القيد'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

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
  String _itemSort = 'name'; // name qty salePrice itemNo
  bool _itemSortAsc = true;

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

  int _compareItems(ItemInfo a, ItemInfo b) {
    final result = switch (_itemSort) {
      'qty' => a.qtyMilli.compareTo(b.qtyMilli),
      'salePrice' => a.salePriceMinor.compareTo(b.salePriceMinor),
      'itemNo' => _compareItemNo(a.itemNo, b.itemNo),
      _ => a.name.compareTo(b.name),
    };
    return _itemSortAsc ? result : -result;
  }

  int _compareItemNo(String a, String b) {
    final ai = int.tryParse(a.trim());
    final bi = int.tryParse(b.trim());
    if (ai != null && bi != null) return ai.compareTo(bi);
    if (a.isEmpty && b.isNotEmpty) return 1;
    if (b.isEmpty && a.isNotEmpty) return -1;
    return a.compareTo(b);
  }

  Widget _itemsTab() {
    final items =
        widget.db
            .items(limit: 1000)
            .where(
              (i) => _matchesAnyWord(
                '${i.name} ${i.nameEn} ${i.itemNo} ${i.barcode} '
                '${i.extraBarcodes} ${i.groupName}',
                _itemSearch,
              ),
            )
            .toList()
          ..sort(_compareItems);
    return Column(
      children: [
        SearchField(
          hint: 'بحث بالاسم أو الإنجليزي أو رقم البند أو الباركود',
          onChanged: (v) => setState(() => _itemSearch = v),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: _dropdown<String>(
                  label: 'الترتيب',
                  icon: Icons.sort_outlined,
                  value: _itemSort,
                  items: const [
                    DropdownMenuItem(value: 'name', child: Text('الاسم')),
                    DropdownMenuItem(value: 'qty', child: Text('الكمية')),
                    DropdownMenuItem(
                      value: 'salePrice',
                      child: Text('سعر البيع'),
                    ),
                    DropdownMenuItem(value: 'itemNo', child: Text('رقم البند')),
                  ],
                  onChanged: (v) => setState(() => _itemSort = v ?? _itemSort),
                ),
              ),
              IconButton(
                tooltip: _itemSortAsc ? 'صاعد' : 'نازل',
                icon: Icon(
                  _itemSortAsc
                      ? Icons.arrow_upward_outlined
                      : Icons.arrow_downward_outlined,
                ),
                onPressed: () => setState(() => _itemSortAsc = !_itemSortAsc),
              ),
              Text(_itemSortAsc ? 'صاعد' : 'نازل'),
            ],
          ),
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
                    final negative = item.qtyMilli < 0;
                    return ListTile(
                      leading: Icon(
                        negative || low
                            ? Icons.warning_amber_outlined
                            : Icons.inventory_2_outlined,
                        color: negative || low ? Colors.red : null,
                      ),
                      title: Text(
                        [
                          if (item.itemNo.isNotEmpty) item.itemNo,
                          item.name,
                          if (item.nameEn.isNotEmpty) item.nameEn,
                        ].join('  '),
                        style: TextStyle(
                          color: item.isStopped ? Colors.grey : null,
                        ),
                      ),
                      subtitle: Text(
                        [
                          if (item.itemType == 'service') 'خدمة',
                          if (item.groupName.isNotEmpty) item.groupName,
                          if (item.barcode.isNotEmpty) 'باركود ${item.barcode}',
                          'بيع ${money(item.salePriceMinor)}',
                          if (item.minSalePriceMinor > 0)
                            'أقل بيع ${money(item.minSalePriceMinor)}',
                          'جملة ${money(item.wholesalePriceMinor)}',
                          'شراء ${money(item.purchasePriceMinor)}',
                          'متوسط تكلفة ${money(item.avgCostMinor)}',
                          if (item.shelf.isNotEmpty) 'رف ${item.shelf}',
                          if (low && !negative)
                            'تنبيه: بلغ الحد الأدنى ${formatQtyMilli(item.minQtyMilli)}',
                          if (item.isStopped) 'موقوف',
                        ].join(' • '),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${formatQtyMilli(item.qtyMilli)} ${item.unitName}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: negative || low
                                      ? Colors.red.shade700
                                      : null,
                                ),
                              ),
                              const Text(
                                'الكمية',
                                style: TextStyle(fontSize: 11),
                              ),
                            ],
                          ),
                          IconButton(
                            tooltip: 'الوحدات',
                            icon: const Icon(Icons.straighten_outlined),
                            onPressed: () => _openItemUnits(item),
                          ),
                          PopupMenuButton<String>(
                            onSelected: (action) {
                              if (action == 'edit') _itemDialog(item: item);
                              if (action == 'units') _openItemUnits(item);
                              if (action == 'delete') _deleteItem(item);
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'edit',
                                child: Text('تعديل'),
                              ),
                              PopupMenuItem(
                                value: 'units',
                                child: Text('الوحدات'),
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

  Future<void> _openItemUnits(ItemInfo item) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _ItemUnitsScreen(db: widget.db, item: item),
      ),
    );
    _refresh();
  }

  Future<void> _itemDialog({ItemInfo? item}) async {
    final isNew = item == null;
    var groups = widget.db.itemGroups();
    String? groupId = item?.groupId;
    if (groupId != null && !groups.any((g) => g.id == groupId)) {
      groupId = null;
    }
    final currencies = widget.db.currencies();
    final currencyCodes = <String>{
      for (final c in currencies) c.code,
      item?.saleCurrency ?? 'YER',
      item?.purchaseCurrency ?? 'YER',
    }.toList();
    String currencyLabel(String code) {
      final c = currencies.where((x) => x.code == code).firstOrNull;
      return c == null ? code : '${c.code}  ${c.nameAr}';
    }

    final nameController = TextEditingController(text: item?.name ?? '');
    final nameEnController = TextEditingController(text: item?.nameEn ?? '');
    final itemNoController = TextEditingController(text: item?.itemNo ?? '');
    final barcodeController = TextEditingController(text: item?.barcode ?? '');
    final extraBarcodesController = TextEditingController(
      text: item?.extraBarcodes ?? '',
    );
    final unitController = TextEditingController(text: item?.unitName ?? 'حبة');
    final saleController = TextEditingController(
      text: _priceText(item?.salePriceMinor ?? 0),
    );
    final wholesaleController = TextEditingController(
      text: _priceText(item?.wholesalePriceMinor ?? 0),
    );
    final purchaseController = TextEditingController(
      text: _priceText(item?.purchasePriceMinor ?? 0),
    );
    final minSaleController = TextEditingController(
      text: _priceText(item?.minSalePriceMinor ?? 0),
    );
    final maxSaleController = TextEditingController(
      text: _priceText(item?.maxSalePriceMinor ?? 0),
    );
    final specialController = TextEditingController(
      text: _priceText(item?.specialPriceMinor ?? 0),
    );
    final shelfController = TextEditingController(text: item?.shelf ?? '');
    final profitController = TextEditingController(
      text: item == null || item.profitBps == 0
          ? ''
          : formatMinor(item.profitBps),
    );
    final defaultQtyController = TextEditingController(
      text: formatQtyMilli(item?.defaultQtyMilli ?? 1000),
    );
    final minQtyController = TextEditingController(
      text: item == null || item.minQtyMilli == 0
          ? ''
          : formatQtyMilli(item.minQtyMilli),
    );
    final controllers = [
      nameController,
      nameEnController,
      itemNoController,
      barcodeController,
      extraBarcodesController,
      unitController,
      saleController,
      wholesaleController,
      purchaseController,
      minSaleController,
      maxSaleController,
      specialController,
      shelfController,
      profitController,
      defaultQtyController,
      minQtyController,
    ];
    var saleCurrency = item?.saleCurrency ?? 'YER';
    var purchaseCurrency = item?.purchaseCurrency ?? 'YER';
    var itemType = item?.itemType ?? 'goods';
    var expiryDate = item?.expiryDate ?? '';
    var isStopped = item?.isStopped ?? false;
    var allowBelowCost = item?.allowBelowCost ?? false;
    var allowNegative = item?.allowNegative ?? false;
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
              'الوحدة الأساسية',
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
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('حقول إضافية'),
              childrenPadding: const EdgeInsets.only(bottom: 8),
              children: [
                _textField(
                  nameEnController,
                  'الاسم الإنجليزي',
                  icon: Icons.language_outlined,
                ),
                _gap,
                _textField(
                  itemNoController,
                  'رقم البند',
                  icon: Icons.pin_outlined,
                ),
                _gap,
                _textField(
                  extraBarcodesController,
                  'باركودات إضافية',
                  icon: Icons.qr_code_2_outlined,
                  hint: 'افصل بينها بمسافة أو فاصلة',
                ),
                _gap,
                _dropdown<String>(
                  label: 'عملة البيع',
                  icon: Icons.payments_outlined,
                  value: saleCurrency,
                  items: [
                    for (final code in currencyCodes)
                      DropdownMenuItem(
                        value: code,
                        child: Text(currencyLabel(code)),
                      ),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => saleCurrency = v ?? saleCurrency),
                ),
                _gap,
                _dropdown<String>(
                  label: 'عملة الشراء',
                  icon: Icons.payments_outlined,
                  value: purchaseCurrency,
                  items: [
                    for (final code in currencyCodes)
                      DropdownMenuItem(
                        value: code,
                        child: Text(currencyLabel(code)),
                      ),
                  ],
                  onChanged: (v) => setDialogState(
                    () => purchaseCurrency = v ?? purchaseCurrency,
                  ),
                ),
                _gap,
                _numField(
                  minSaleController,
                  'أقل سعر بيع',
                  icon: Icons.arrow_downward_outlined,
                ),
                _gap,
                _numField(
                  maxSaleController,
                  'أعلى سعر بيع',
                  icon: Icons.arrow_upward_outlined,
                ),
                _gap,
                _numField(
                  specialController,
                  'السعر الخاص',
                  icon: Icons.star_outline,
                ),
                _gap,
                _textField(shelfController, 'الرف', icon: Icons.shelves),
                _gap,
                _dropdown<String>(
                  label: 'نوع الصنف',
                  icon: Icons.category_outlined,
                  value: itemType,
                  items: const [
                    DropdownMenuItem(value: 'goods', child: Text('سلعي')),
                    DropdownMenuItem(value: 'service', child: Text('خدمة')),
                  ],
                  onChanged: (v) =>
                      setDialogState(() => itemType = v ?? itemType),
                ),
                _gap,
                Row(
                  children: [
                    Expanded(
                      child: DateField(
                        label: 'تاريخ الانتهاء',
                        value: expiryDate.isEmpty ? 'بدون تاريخ' : expiryDate,
                        onChanged: (v) => setDialogState(() => expiryDate = v),
                      ),
                    ),
                    if (expiryDate.isNotEmpty)
                      IconButton(
                        tooltip: 'مسح تاريخ الانتهاء',
                        icon: const Icon(Icons.clear),
                        onPressed: () => setDialogState(() => expiryDate = ''),
                      ),
                  ],
                ),
                _gap,
                _numField(
                  profitController,
                  'نسبة الربح %',
                  icon: Icons.percent_outlined,
                ),
                _gap,
                _numField(
                  defaultQtyController,
                  'الكمية الافتراضية',
                  icon: Icons.numbers_outlined,
                ),
                _switchTile(
                  'إيقاف الصنف',
                  isStopped,
                  (v) => setDialogState(() => isStopped = v),
                ),
                _switchTile(
                  'السماح بالبيع أقل من التكلفة',
                  allowBelowCost,
                  (v) => setDialogState(() => allowBelowCost = v),
                ),
                _switchTile(
                  'السماح بكميات سالبة',
                  allowNegative,
                  (v) => setDialogState(() => allowNegative = v),
                ),
              ],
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
                final minSale = _moneyOrZero(minSaleController.text);
                final maxSale = _moneyOrZero(maxSaleController.text);
                final special = _moneyOrZero(specialController.text);
                final minQty = _qtyOrZero(minQtyController.text);
                final defaultQty = _qtyOrZero(defaultQtyController.text);
                final profitBps = profitController.text.trim().isEmpty
                    ? 0
                    : parsePercentToBps(profitController.text);
                if (nameController.text.trim().isEmpty) {
                  setDialogState(() => error = 'اسم الصنف مطلوب');
                  return;
                }
                if (sale == null ||
                    wholesale == null ||
                    purchase == null ||
                    minSale == null ||
                    maxSale == null ||
                    special == null ||
                    minQty == null ||
                    defaultQty == null ||
                    profitBps == null ||
                    profitBps < 0) {
                  setDialogState(
                    () => error = 'تحقق من الأسعار والكميات ونسبة الربح',
                  );
                  return;
                }
                if (minSale > 0 && maxSale > 0 && minSale > maxSale) {
                  setDialogState(
                    () => error = 'أقل سعر بيع أكبر من أعلى سعر بيع',
                  );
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
                    nameEn: nameEnController.text.trim(),
                    itemNo: itemNoController.text.trim(),
                    extraBarcodes: extraBarcodesController.text.trim(),
                    saleCurrency: saleCurrency,
                    purchaseCurrency: purchaseCurrency,
                    minSalePriceMinor: minSale,
                    maxSalePriceMinor: maxSale,
                    specialPriceMinor: special,
                    shelf: shelfController.text.trim(),
                    itemType: itemType,
                    isStopped: isStopped,
                    allowBelowCost: allowBelowCost,
                    allowNegative: allowNegative,
                    defaultQtyMilli: defaultQty == 0 ? 1000 : defaultQty,
                    profitBps: profitBps,
                    expiryDate: expiryDate,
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
    for (final c in controllers) {
      c.dispose();
    }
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

// ---------------------------------------------------------------------------
// Item units (packaging units with their own pricing).
// ---------------------------------------------------------------------------

class _ItemUnitsScreen extends StatefulWidget {
  const _ItemUnitsScreen({required this.db, required this.item});
  final AlWafiDb db;
  final ItemInfo item;

  @override
  State<_ItemUnitsScreen> createState() => _ItemUnitsScreenState();
}

class _ItemUnitsScreenState extends State<_ItemUnitsScreen> {
  void _refresh() {
    if (mounted) setState(() {});
  }

  /// Base-item price scaled by the unit factor (minor units, rounded).
  int _scaled(int baseMinor, int factorMilli) =>
      divRound(baseMinor * factorMilli, 1000);

  Future<void> _distributePricing(List<ItemUnit> units) async {
    if (units.isEmpty) return;
    final ok = await confirmDialog(
      context,
      'توزيع التسعيرة تلقائياً',
      'حساب أسعار كل وحدة من أسعار الصنف الأساسية × معامل العبوة؟ '
          'سيستبدل هذا الأسعار الحالية للوحدات.',
    );
    if (!ok || !mounted) return;
    try {
      final item = widget.item;
      for (final u in units) {
        widget.db.saveItemUnit(
          id: u.id,
          itemId: u.itemId,
          unitName: u.unitName,
          factorMilli: u.factorMilli,
          purchasePriceMinor: _scaled(item.purchasePriceMinor, u.factorMilli),
          minSalePriceMinor: _scaled(item.minSalePriceMinor, u.factorMilli),
          salePriceMinor: _scaled(item.salePriceMinor, u.factorMilli),
          wholesalePriceMinor: _scaled(item.wholesalePriceMinor, u.factorMilli),
          specialPriceMinor: _scaled(item.specialPriceMinor, u.factorMilli),
          maxSalePriceMinor: _scaled(item.maxSalePriceMinor, u.factorMilli),
          barcode: u.barcode,
          extraBarcodes: u.extraBarcodes,
          forStock: u.forStock,
          forPurchase: u.forPurchase,
          forSale: u.forSale,
        );
      }
      _refresh();
      if (mounted) showOk(context, 'تم توزيع التسعيرة على الوحدات');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _deleteUnit(ItemUnit unit) async {
    final ok = await confirmDialog(
      context,
      'حذف وحدة',
      'حذف وحدة «${unit.unitName}» من «${widget.item.name}»؟',
    );
    if (!ok || !mounted) return;
    try {
      widget.db.deleteItemUnit(unit.id);
      _refresh();
      if (mounted) showOk(context, 'تم حذف الوحدة');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _unitDialog({ItemUnit? unit}) async {
    final isNew = unit == null;
    final item = widget.item;
    final nameController = TextEditingController(text: unit?.unitName ?? '');
    final factorController = TextEditingController(
      text: unit == null ? '' : formatQtyMilli(unit.factorMilli),
    );
    final purchaseController = TextEditingController(
      text: _priceText(unit?.purchasePriceMinor ?? 0),
    );
    final minSaleController = TextEditingController(
      text: _priceText(unit?.minSalePriceMinor ?? 0),
    );
    final saleController = TextEditingController(
      text: _priceText(unit?.salePriceMinor ?? 0),
    );
    final wholesaleController = TextEditingController(
      text: _priceText(unit?.wholesalePriceMinor ?? 0),
    );
    final specialController = TextEditingController(
      text: _priceText(unit?.specialPriceMinor ?? 0),
    );
    final maxSaleController = TextEditingController(
      text: _priceText(unit?.maxSalePriceMinor ?? 0),
    );
    final barcodeController = TextEditingController(text: unit?.barcode ?? '');
    final extraBarcodesController = TextEditingController(
      text: unit?.extraBarcodes ?? '',
    );
    final controllers = [
      nameController,
      factorController,
      purchaseController,
      minSaleController,
      saleController,
      wholesaleController,
      specialController,
      maxSaleController,
      barcodeController,
      extraBarcodesController,
    ];
    var forStock = unit?.forStock ?? true;
    var forPurchase = unit?.forPurchase ?? true;
    var forSale = unit?.forSale ?? true;
    String? error;

    // Fills only the price fields left at zero: base price x factor.
    void fillZeroPrices(void Function(void Function()) setDialogState) {
      final factor = _qtyOrZero(factorController.text) ?? 0;
      if (factor <= 0) {
        setDialogState(() => error = 'أدخل معامل العبوة أولاً');
        return;
      }
      void fill(TextEditingController c, int baseMinor) {
        if ((_moneyOrZero(c.text) ?? 0) == 0 && baseMinor > 0) {
          c.text = formatMinor(_scaled(baseMinor, factor));
        }
      }

      setDialogState(() {
        error = null;
        fill(purchaseController, item.purchasePriceMinor);
        fill(minSaleController, item.minSalePriceMinor);
        fill(saleController, item.salePriceMinor);
        fill(wholesaleController, item.wholesalePriceMinor);
        fill(specialController, item.specialPriceMinor);
        fill(maxSaleController, item.maxSalePriceMinor);
      });
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(isNew ? 'وحدة جديدة' : 'تعديل وحدة'),
          content: _dialogBody([
            Text(
              '${item.name} • الوحدة الأساسية: ${item.unitName}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            _gap,
            _textField(
              nameController,
              'اسم الوحدة',
              icon: Icons.straighten_outlined,
              hint: 'كرتون، درزن، علبة…',
            ),
            _gap,
            _numField(
              factorController,
              'معامل العبوة (كم وحدة أساسية فيها)',
              icon: Icons.numbers_outlined,
              hint: 'مثال: 12',
            ),
            _gap,
            OutlinedButton.icon(
              onPressed: () => fillZeroPrices(setDialogState),
              icon: const Icon(Icons.auto_fix_high_outlined),
              label: const Text('توزيع التسعيرة تلقائياً'),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'يملأ الأسعار المتروكة صفراً: سعر الأساسي × المعامل، '
                'ويحدث ذلك تلقائياً عند إضافة وحدة جديدة أيضاً.',
                style: TextStyle(fontSize: 12),
              ),
            ),
            _gap,
            _numField(
              purchaseController,
              'سعر الشراء',
              icon: Icons.shopping_cart_outlined,
            ),
            _gap,
            _numField(
              minSaleController,
              'أقل سعر بيع',
              icon: Icons.arrow_downward_outlined,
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
              specialController,
              'السعر الخاص',
              icon: Icons.star_outline,
            ),
            _gap,
            _numField(
              maxSaleController,
              'أعلى سعر بيع',
              icon: Icons.arrow_upward_outlined,
            ),
            _gap,
            _textField(
              barcodeController,
              'الباركود',
              icon: Icons.qr_code_2_outlined,
            ),
            _gap,
            _textField(
              extraBarcodesController,
              'باركودات إضافية',
              icon: Icons.qr_code_2_outlined,
            ),
            _switchTile(
              'للمخزون',
              forStock,
              (v) => setDialogState(() => forStock = v),
            ),
            _switchTile(
              'للمشتريات',
              forPurchase,
              (v) => setDialogState(() => forPurchase = v),
            ),
            _switchTile(
              'للمبيعات',
              forSale,
              (v) => setDialogState(() => forSale = v),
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
                final factor = _qtyOrZero(factorController.text);
                var purchase = _moneyOrZero(purchaseController.text);
                var minSale = _moneyOrZero(minSaleController.text);
                var sale = _moneyOrZero(saleController.text);
                var wholesale = _moneyOrZero(wholesaleController.text);
                var special = _moneyOrZero(specialController.text);
                var maxSale = _moneyOrZero(maxSaleController.text);
                if (nameController.text.trim().isEmpty) {
                  setDialogState(() => error = 'اسم الوحدة مطلوب');
                  return;
                }
                if (factor == null || factor <= 0) {
                  setDialogState(
                    () => error = 'معامل العبوة يجب أن يكون أكبر من صفر',
                  );
                  return;
                }
                if (purchase == null ||
                    minSale == null ||
                    sale == null ||
                    wholesale == null ||
                    special == null ||
                    maxSale == null) {
                  setDialogState(() => error = 'تحقق من الأسعار');
                  return;
                }
                if (isNew) {
                  // Auto-pricing on add: zero prices come from the base unit.
                  if (purchase == 0) {
                    purchase = _scaled(item.purchasePriceMinor, factor);
                  }
                  if (minSale == 0) {
                    minSale = _scaled(item.minSalePriceMinor, factor);
                  }
                  if (sale == 0) sale = _scaled(item.salePriceMinor, factor);
                  if (wholesale == 0) {
                    wholesale = _scaled(item.wholesalePriceMinor, factor);
                  }
                  if (special == 0) {
                    special = _scaled(item.specialPriceMinor, factor);
                  }
                  if (maxSale == 0) {
                    maxSale = _scaled(item.maxSalePriceMinor, factor);
                  }
                }
                try {
                  widget.db.saveItemUnit(
                    id: unit?.id,
                    itemId: item.id,
                    unitName: nameController.text,
                    factorMilli: factor,
                    purchasePriceMinor: purchase,
                    minSalePriceMinor: minSale,
                    salePriceMinor: sale,
                    wholesalePriceMinor: wholesale,
                    specialPriceMinor: special,
                    maxSalePriceMinor: maxSale,
                    barcode: barcodeController.text.trim(),
                    extraBarcodes: extraBarcodesController.text.trim(),
                    forStock: forStock,
                    forPurchase: forPurchase,
                    forSale: forSale,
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
    for (final c in controllers) {
      c.dispose();
    }
    if (saved == true && mounted) {
      _refresh();
      showOk(context, isNew ? 'تمت إضافة الوحدة' : 'تم حفظ التعديل');
    }
  }

  Widget _flag(bool value) => Icon(
    value ? Icons.check_circle_outline : Icons.remove_circle_outline,
    size: 18,
    color: value ? Colors.green.shade700 : Colors.grey,
  );

  @override
  Widget build(BuildContext context) {
    final units = widget.db.itemUnits(widget.item.id);
    return Scaffold(
      appBar: AppBar(title: Text('وحدات ${widget.item.name}')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              'الوحدة الأساسية: ${widget.item.unitName} • '
              'بيع ${money(widget.item.salePriceMinor)} • '
              'شراء ${money(widget.item.purchasePriceMinor)}',
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton.icon(
              onPressed: units.isEmpty ? null : () => _distributePricing(units),
              icon: const Icon(Icons.auto_fix_high_outlined),
              label: const Text('توزيع التسعيرة تلقائياً'),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: units.isEmpty
                ? const EmptyState(
                    'لا توجد وحدات إضافية بعد',
                    icon: Icons.straighten_outlined,
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.only(bottom: 88),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('الوحدة')),
                          DataColumn(label: Text('المعامل'), numeric: true),
                          DataColumn(label: Text('شراء'), numeric: true),
                          DataColumn(label: Text('أقل بيع'), numeric: true),
                          DataColumn(label: Text('بيع'), numeric: true),
                          DataColumn(label: Text('جملة'), numeric: true),
                          DataColumn(label: Text('خاص'), numeric: true),
                          DataColumn(label: Text('أعلى بيع'), numeric: true),
                          DataColumn(label: Text('الباركود')),
                          DataColumn(label: Text('للمخزون')),
                          DataColumn(label: Text('للمشتريات')),
                          DataColumn(label: Text('للمبيعات')),
                          DataColumn(label: Text('إجراءات')),
                        ],
                        rows: [
                          for (final u in units)
                            DataRow(
                              cells: [
                                DataCell(Text(u.unitName)),
                                DataCell(Text(formatQtyMilli(u.factorMilli))),
                                DataCell(Text(money(u.purchasePriceMinor))),
                                DataCell(Text(money(u.minSalePriceMinor))),
                                DataCell(Text(money(u.salePriceMinor))),
                                DataCell(Text(money(u.wholesalePriceMinor))),
                                DataCell(Text(money(u.specialPriceMinor))),
                                DataCell(Text(money(u.maxSalePriceMinor))),
                                DataCell(
                                  Text(
                                    [
                                      u.barcode,
                                      u.extraBarcodes,
                                    ].where((b) => b.isNotEmpty).join(' '),
                                  ),
                                ),
                                DataCell(_flag(u.forStock)),
                                DataCell(_flag(u.forPurchase)),
                                DataCell(_flag(u.forSale)),
                                DataCell(
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'تعديل',
                                        icon: const Icon(Icons.edit_outlined),
                                        onPressed: () => _unitDialog(unit: u),
                                      ),
                                      IconButton(
                                        tooltip: 'حذف',
                                        icon: const Icon(
                                          Icons.delete_outline,
                                          color: Colors.red,
                                        ),
                                        onPressed: () => _deleteUnit(u),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _unitDialog(),
        icon: const Icon(Icons.add),
        label: const Text('وحدة جديدة'),
      ),
    );
  }
}
