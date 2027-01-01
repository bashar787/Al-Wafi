import 'package:flutter/material.dart';

import '../core/accounting.dart';
import '../data/db.dart';
import '../data/models.dart';
import 'common.dart';

const _roles = <String, String>{
  'admin': 'مدير النظام',
  'accountant': 'محاسب',
  'cashier': 'كاشير',
  'stock': 'أمين مخزون',
};

String _fileName(String path) => path.split('/').last;

/// Users/roles, audit log, and backup export/import.
class SecurityScreen extends StatefulWidget {
  const SecurityScreen({super.key, required this.db});

  final AlWafiDb db;

  @override
  State<SecurityScreen> createState() => _SecurityScreenState();
}

class _SecurityScreenState extends State<SecurityScreen> {
  String? _lastExportPath;

  AlWafiDb get db => widget.db;

  @override
  Widget build(BuildContext context) {
    final users = db.users();
    final currentUser = db.currentUser;
    final audit = db.auditLog();
    final backups = db.listBackups();
    return Scaffold(
      appBar: AppBar(
        title: const Text('الأمان والنسخ الاحتياطي'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() {}),
          ),
        ],
      ),
      body: ListView(
        children: [
          SectionTitle(
            'المستخدمون والأدوار',
            trailing: IconButton(
              tooltip: 'إضافة مستخدم',
              icon: const Icon(Icons.person_add_outlined),
              onPressed: () => _editUser(null),
            ),
          ),
          if (users.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text('لا يوجد مستخدمون بعد.'),
            ),
          for (final user in users)
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: ListTile(
                leading: CircleAvatar(
                  child: Text(user.name.isEmpty ? '؟' : user.name[0]),
                ),
                title: Text(user.name),
                subtitle: Text(
                  '${user.roleLabelAr}'
                  '${user.isActive ? '' : ' • غير نشط'}'
                  '${user.name == currentUser ? ' • المستخدم الحالي' : ''}',
                ),
                trailing: user.name == currentUser
                    ? const Chip(
                        label: Text('الحالي'),
                        visualDensity: VisualDensity.compact,
                      )
                    : TextButton(
                        onPressed: () {
                          try {
                            db.setSetting('current_user', user.name);
                            setState(() {});
                            showOk(
                              context,
                              'أصبح «${user.name}» المستخدم الحالي',
                            );
                          } catch (e) {
                            showError(context, e);
                          }
                        },
                        child: const Text('تعيين حالي'),
                      ),
                onTap: () => _editUser(user),
              ),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              'يُسجَّل اسم المستخدم الحالي في سجل التدقيق مع كل عملية. '
              'اضغط على مستخدم لتعديل اسمه أو دوره.',
            ),
          ),
          const SectionTitle('النسخ الاحتياطي'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: _exportBackup,
                  icon: const Icon(Icons.backup_outlined),
                  label: const Text('تصدير نسخة احتياطية الآن'),
                ),
                if (_lastExportPath != null) ...[
                  const SizedBox(height: 8),
                  const Text('مسار آخر نسخة مُصدَّرة:'),
                  SelectableText(_lastExportPath!),
                ],
              ],
            ),
          ),
          if (backups.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text('لا توجد نسخ احتياطية محفوظة بعد.'),
            ),
          for (final path in backups)
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: ListTile(
                leading: const Icon(Icons.archive_outlined),
                title: Text(_fileName(path)),
                subtitle: Text(path),
                trailing: OutlinedButton(
                  onPressed: () => _importBackup(path),
                  child: const Text('استعادة'),
                ),
              ),
            ),
          SectionTitle(
            'سجل التدقيق',
            trailing: IconButton(
              tooltip: 'تحديث السجل',
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() {}),
            ),
          ),
          if (audit.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text('سجل التدقيق فارغ.'),
            ),
          for (final record in audit)
            ListTile(
              dense: true,
              leading: const Icon(Icons.fact_check_outlined),
              title: Text(record.action),
              subtitle: Text(
                [
                  record.actor,
                  record.entity,
                  if (record.details.isNotEmpty) record.details,
                ].join(' • '),
              ),
              trailing: Text(
                record.createdAt.replaceFirst('T', ' ').split('.').first,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Future<void> _editUser(UserRecord? user) async {
    final nameController = TextEditingController(text: user?.name ?? '');
    var role = _roles.containsKey(user?.role) ? user!.role : 'cashier';
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(user == null ? 'إضافة مستخدم' : 'تعديل مستخدم'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: fieldDeco('اسم المستخدم'),
                autofocus: true,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: role,
                decoration: fieldDeco('الدور'),
                items: [
                  for (final entry in _roles.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) setDialogState(() => role = v);
                },
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error!, style: TextStyle(color: Colors.red.shade700)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (nameController.text.trim().isEmpty) {
                  setDialogState(() => error = 'اسم المستخدم مطلوب');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    final name = nameController.text.trim();
    nameController.dispose();
    if (saved != true || !mounted) return;
    try {
      db.saveUser(id: user?.id, name: name, role: role);
      // Keep the current-user pointer valid when renaming that user.
      if (user != null && db.currentUser == user.name && name != user.name) {
        db.setSetting('current_user', name);
      }
      setState(() {});
      showOk(context, 'تم حفظ المستخدم');
    } catch (e) {
      showError(context, e);
    }
  }

  Future<void> _exportBackup() async {
    try {
      final path = db.exportBackup();
      setState(() => _lastExportPath = path);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('تم إنشاء النسخة الاحتياطية'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('حُفظت النسخة في المسار التالي:'),
              const SizedBox(height: 8),
              SelectableText(path),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('تم'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _importBackup(String path) async {
    var understood = false;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          icon: Icon(
            Icons.warning_amber_outlined,
            color: Colors.red.shade700,
            size: 36,
          ),
          title: const Text('استعادة نسخة احتياطية؟'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'سيتم استبدال جميع البيانات الحالية بمحتوى النسخة:\n'
                '${_fileName(path)}',
              ),
              const SizedBox(height: 8),
              const Text(
                'قبل الاستبدال ستؤخذ تلقائياً نسخة أمان من البيانات الحالية، '
                'ويمكن الرجوع إليها من قائمة النسخ. لا يمكن التراجع عن '
                'الاستعادة نفسها إلا باستعادة نسخة الأمان.',
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: understood,
                onChanged: (v) => setDialogState(() => understood = v ?? false),
                title: const Text('أفهم أن البيانات الحالية ستُستبدل'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red.shade700,
              ),
              onPressed: understood ? () => Navigator.pop(ctx, true) : null,
              child: const Text('استعادة الآن'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      db.importBackup(path);
      setState(() => _lastExportPath = null);
      showOk(
        context,
        'تمت الاستعادة بنجاح، وأُخذت نسخة أمان من البيانات السابقة',
      );
    } catch (e) {
      showError(context, e);
    }
  }
}

/// Company data, currencies, general options, limits, default accounts,
/// shifts, job types, branches, and employees.
///
/// Toggle and dropdown settings save immediately through
/// [AlWafiDb.setSetting]; text forms save with their section's save button.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key, required this.db});

  final AlWafiDb db;

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  AlWafiDb get db => widget.db;

  /// Text-setting controllers keyed by settings key.
  final _controllers = <String, TextEditingController>{};
  final _rateControllers = <String, TextEditingController>{};
  late final TextEditingController _taxPercent;
  late final TextEditingController _commissionPercent;

  static const _companyKeys = <String>[
    'company_name',
    'company_phone',
    'company_address',
    'header_ar_1',
    'header_ar_2',
    'header_ar_3',
    'header_en_1',
    'header_en_2',
    'header_en_3',
    'company_building',
    'company_district',
    'company_street',
    'company_city',
    'company_governorate',
    'company_country',
    'company_cr',
    'company_postal',
    'company_extra_phone',
    'company_authority',
    'company_other_id',
    'logo_path',
    'header_image_path',
    'footer_image_path',
    'stamp_image_path',
    'watermark_opacity',
  ];

  static const _generalTextKeys = <String>[
    'scale_prefix',
    'scale_lengths',
    'notify_country_code',
    'notify_template',
  ];

  static const _numberKeys = <String>[
    'edit_lock_days',
    'screen_decimals',
    'report_decimals',
    'font_scale_percent',
    'debit_label',
    'credit_label',
  ];

  /// Seeded defaults, used when a key is absent from an older database.
  static const _boolDefaults = <String, bool>{
    'update_purchase_price': true,
    'update_sale_price_from_purchase': true,
    'last_purchase_in_sale': true,
    'last_supplier_price': true,
    'last_customer_price': true,
    'unify_cost_across_warehouses': true,
    'show_warehouse_cashier': true,
    'statement_totals': true,
    'auto_price_units': true,
    'decimal_small_unit': true,
    'search_any_word': true,
    'show_qty_all_units': true,
    'multi_currency': true,
    'round_on_total': false,
    'reference_in_reports': true,
    'allow_negative_stock': false,
    'allow_cash_overdraft': false,
    'branch_scoped_lists': false,
    'clear_after_save': true,
    'fraction_qty_display': false,
    'show_only_stocked_items': false,
    'vat_enabled': false,
    'price_includes_tax': false,
    'expiry_enabled': false,
    'item_images': false,
    'scale_barcode': false,
    'serial_enabled': false,
    'pharmacy_mode': false,
    'hotel_mode': false,
    'cold_store_mode': false,
    'exchange_vouchers': false,
    'einvoice_qr': false,
    'notify_receipt_payment': false,
  };

  /// (key, label, subtitle) for every seeded boolean option.
  static const _toggles = <(String, String, String)>[
    (
      'update_purchase_price',
      'تحديث سعر الشراء تلقائياً',
      'يُحدَّث سعر شراء الصنف من آخر فاتورة مشتريات',
    ),
    (
      'update_sale_price_from_purchase',
      'تحديث سعر البيع من الشراء',
      'يُحدَّث سعر البيع عند تغيّر سعر الشراء',
    ),
    ('last_purchase_in_sale', 'إظهار آخر سعر شراء في البيع', ''),
    (
      'last_supplier_price',
      'آخر أسعار المورد',
      'تذكّر آخر سعر شراء من كل مورد',
    ),
    ('last_customer_price', 'آخر أسعار العميل', 'تذكّر آخر سعر بيع لكل عميل'),
    ('unify_cost_across_warehouses', 'توحيد التكلفة بين المخازن', ''),
    ('show_warehouse_cashier', 'إظهار المخزن للكاشير', ''),
    (
      'statement_totals',
      'إجمالي مدين/دائن في الكشوف',
      'إظهار سطر الإجمالي في كشف الحساب وكشف الطرف',
    ),
    ('auto_price_units', 'تسعير الوحدات تلقائياً', ''),
    (
      'decimal_small_unit',
      'كسور الوحدة الصغرى',
      'السماح بكميات كسرية للوحدة الصغرى',
    ),
    ('search_any_word', 'البحث بأي كلمة', 'البحث عن الصنف بأي كلمة من اسمه'),
    ('show_qty_all_units', 'إظهار الكمية بكل الوحدات', ''),
    ('multi_currency', 'تعدد العملات', 'السماح بفواتير وسندات بعملات أخرى'),
    ('round_on_total', 'التقريب على الإجمالي', ''),
    ('reference_in_reports', 'إظهار المرجع في التقارير', ''),
    (
      'allow_negative_stock',
      'السماح بمخزون سالب',
      'تحذير: قد تخرج كميات غير متوفرة فتصبح الأرصدة سالبة',
    ),
    (
      'allow_cash_overdraft',
      'السماح بالصرف دون رصيد',
      'تحذير: قد يصبح رصيد الصندوق/البنك سالباً',
    ),
    ('branch_scoped_lists', 'حصر القوائم بالفرع الحالي', ''),
    ('clear_after_save', 'تفريغ الشاشة بعد الحفظ', ''),
    ('fraction_qty_display', 'عرض الكميات ككسور', ''),
    (
      'show_only_stocked_items',
      'إظهار ذوي الكمية فقط',
      'إخفاء الأصناف صفرية الكمية من قوائم البيع',
    ),
    ('vat_enabled', 'ضريبة القيمة المضافة', ''),
    ('price_includes_tax', 'السعر شامل الضريبة', ''),
    ('expiry_enabled', 'تفعيل تاريخ الانتهاء', ''),
    ('item_images', 'صور الأصناف', ''),
    ('scale_barcode', 'باركود الميزان', 'قراءة الوزن/السعر من باركود الميزان'),
    ('serial_enabled', 'الأرقام التسلسلية', ''),
    ('pharmacy_mode', 'وضع الصيدليات', ''),
    ('hotel_mode', 'وضع الفنادق', ''),
    ('cold_store_mode', 'وضع الثلاجات', ''),
    ('exchange_vouchers', 'سندات الصرافة', ''),
    ('einvoice_qr', 'فواتير إلكترونية برمز QR', ''),
    (
      'notify_receipt_payment',
      'إشعارات قبض/صرف',
      'إرسال إشعار للطرف عند سند قبض أو صرف',
    ),
  ];

  static const _defaultAccounts = <(String, String)>[
    ('acc_customers', 'حساب العملاء'),
    ('acc_suppliers', 'حساب الموردين'),
    ('acc_cash', 'حساب الصندوق'),
    ('acc_bank', 'حساب البنك'),
    ('acc_inventory', 'حساب المخزون'),
    ('acc_drivers', 'حساب السائقين'),
    ('acc_salaries_payable', 'حساب رواتب مستحقة'),
    ('acc_salespersons', 'حساب المندوبين'),
  ];

  @override
  void initState() {
    super.initState();
    for (final key in [..._companyKeys, ..._generalTextKeys, ..._numberKeys]) {
      _controllers[key] = TextEditingController(text: db.setting(key));
    }
    _taxPercent = TextEditingController(
      text: formatMinor(int.tryParse(db.setting('default_tax_bps')) ?? 0),
    );
    _commissionPercent = TextEditingController(
      text: formatMinor(int.tryParse(db.setting('commission_bps')) ?? 0),
    );
    for (final currency in db.currencies()) {
      _rateControllers[currency.code] = TextEditingController(
        text: currency.rateScaled == 0
            ? ''
            : formatRateScaled(currency.rateScaled),
      );
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    for (final c in _rateControllers.values) {
      c.dispose();
    }
    _taxPercent.dispose();
    _commissionPercent.dispose();
    super.dispose();
  }

  bool _flag(String key) {
    final value = db.setting(key);
    if (value.isEmpty) return _boolDefaults[key] ?? false;
    return value == '1';
  }

  Future<void> _setFlag(String key, bool value) async {
    if (key == 'allow_cash_overdraft' && value) {
      final ok = await confirmDialog(
        context,
        'السماح بالصرف دون رصيد؟',
        'بتفعيل هذا الخيار يمكن صرف مبالغ أكبر من رصيد الصندوق/البنك، '
            'فيصبح الرصيد سالباً وتفقد التقارير دقتها. هل أنت متأكد؟',
      );
      if (!ok || !mounted) return;
    }
    if (key == 'allow_negative_stock' && value) {
      final ok = await confirmDialog(
        context,
        'السماح بمخزون سالب؟',
        'بتفعيل هذا الخيار يمكن بيع كميات غير متوفرة، فتصبح أرصدة '
            'المخزون وتقييمه سالبة. هل أنت متأكد؟',
      );
      if (!ok || !mounted) return;
    }
    try {
      db.setSetting(key, value ? '1' : '0');
      setState(() {});
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  /// Saves only changed values, so the audit log stays meaningful.
  void _saveKeys(List<String> keys) {
    for (final key in keys) {
      final value = _controllers[key]!.text.trim();
      if (db.setting(key) != value) db.setSetting(key, value);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات النظام')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _section(
            'بيانات المنشأة',
            Icons.storefront_outlined,
            initiallyExpanded: true,
            children: _companyFields(),
          ),
          _section(
            'العملات وأسعار الصرف',
            Icons.currency_exchange_outlined,
            children: _currencyFields(),
          ),
          _section(
            'خيارات عامة',
            Icons.tune_outlined,
            children: _generalFields(),
          ),
          _section(
            'أرقام وحدود',
            Icons.pin_outlined,
            children: _numberFields(),
          ),
          _section(
            'حسابات افتراضية',
            Icons.account_balance_outlined,
            children: _defaultAccountFields(),
          ),
          _section(
            'الورديات',
            Icons.schedule_outlined,
            children: _shiftFields(),
          ),
          _section(
            'الوظائف والفروع والموظفون',
            Icons.groups_outlined,
            children: _peopleFields(),
          ),
        ],
      ),
    );
  }

  Widget _section(
    String title,
    IconData icon, {
    bool initiallyExpanded = false,
    required List<Widget> children,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        leading: Icon(icon),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        initiallyExpanded: initiallyExpanded,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: children,
      ),
    );
  }

  Widget _textField(
    String key,
    String label, {
    String? hint,
    TextInputType? keyboardType,
    TextDirection? textDirection,
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: _controllers[key],
        keyboardType: keyboardType,
        textDirection: textDirection,
        maxLines: maxLines,
        decoration: fieldDeco(label, hint: hint),
      ),
    );
  }

  Widget _saveButton(String label, VoidCallback onPressed) {
    return FilledButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.save_outlined),
      label: Text(label),
    );
  }

  // ---------- company ----------

  List<Widget> _companyFields() {
    const ltr = TextDirection.ltr;
    return [
      _textField('company_name', 'اسم المنشأة'),
      _textField(
        'company_phone',
        'الهاتف',
        keyboardType: TextInputType.phone,
        textDirection: ltr,
      ),
      _textField('company_address', 'العنوان', maxLines: 2),
      const _SubTitle('أسطر الترويسة بالعربية'),
      _textField('header_ar_1', 'سطر ترويسة عربي 1'),
      _textField('header_ar_2', 'سطر ترويسة عربي 2'),
      _textField('header_ar_3', 'سطر ترويسة عربي 3'),
      const _SubTitle('أسطر الترويسة بالإنجليزية'),
      _textField('header_en_1', 'Header line 1 (EN)', textDirection: ltr),
      _textField('header_en_2', 'Header line 2 (EN)', textDirection: ltr),
      _textField('header_en_3', 'Header line 3 (EN)', textDirection: ltr),
      const _SubTitle('العنوان التفصيلي والبيانات الرسمية'),
      _textField('company_building', 'المبنى'),
      _textField('company_district', 'الحي'),
      _textField('company_street', 'الشارع'),
      _textField('company_city', 'المدينة'),
      _textField('company_governorate', 'المحافظة'),
      _textField('company_country', 'البلد'),
      _textField('company_cr', 'السجل التجاري', textDirection: ltr),
      _textField(
        'company_postal',
        'الرمز البريدي',
        keyboardType: TextInputType.number,
        textDirection: ltr,
      ),
      _textField(
        'company_extra_phone',
        'رقم إضافي',
        keyboardType: TextInputType.phone,
        textDirection: ltr,
      ),
      _textField('company_authority', 'الجهة'),
      _textField('company_other_id', 'معرّف آخر', textDirection: ltr),
      const _SubTitle('صور الطباعة (مسارات ملفات)'),
      _textField('logo_path', 'مسار الشعار', textDirection: ltr),
      _textField('header_image_path', 'مسار صورة الرأس', textDirection: ltr),
      _textField('footer_image_path', 'مسار صورة التذييل', textDirection: ltr),
      _textField('stamp_image_path', 'مسار صورة الختم', textDirection: ltr),
      _textField(
        'watermark_opacity',
        'شفافية العلامة المائية %',
        hint: 'من 0 إلى 100',
        keyboardType: TextInputType.number,
        textDirection: ltr,
      ),
      _saveButton('حفظ بيانات المنشأة', _saveCompany),
    ];
  }

  void _saveCompany() {
    final opacityText = _controllers['watermark_opacity']!.text.trim();
    final opacity = int.tryParse(opacityText);
    if (opacityText.isNotEmpty &&
        (opacity == null || opacity < 0 || opacity > 100)) {
      showError(context, ArgumentError('شفافية العلامة المائية بين 0 و100'));
      return;
    }
    try {
      _saveKeys(_companyKeys);
      setState(() {});
      showOk(context, 'تم حفظ بيانات المنشأة');
    } catch (e) {
      showError(context, e);
    }
  }

  // ---------- currencies ----------

  List<Widget> _currencyFields() {
    final currencies = db.currencies();
    final base = currencies.where((c) => c.isBase).firstOrNull;
    return [
      Text(
        'سعر الصرف: كم وحدة من العملة الأساسية'
        '${base == null ? '' : ' (${base.nameAr})'} '
        'مقابل وحدة واحدة من العملة الأخرى.',
      ),
      const SizedBox(height: 12),
      for (final currency in currencies)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${currency.nameAr} (${currency.code})',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      currency.isBase
                          ? 'العملة الأساسية — سعرها 1 دائماً'
                          : 'الرمز: ${currency.symbol}',
                    ),
                  ],
                ),
              ),
              if (!currency.isBase) ...[
                SizedBox(
                  width: 140,
                  child: TextField(
                    controller: _rateControllers[currency.code],
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textDirection: TextDirection.ltr,
                    decoration: fieldDeco('سعر الصرف'),
                  ),
                ),
                IconButton(
                  tooltip: 'حفظ سعر صرف ${currency.code}',
                  icon: const Icon(Icons.save_outlined),
                  onPressed: () => _saveRate(currency),
                ),
              ],
            ],
          ),
        ),
    ];
  }

  void _saveRate(CurrencyInfo currency) {
    final rate = parseRateScaled(_rateControllers[currency.code]?.text ?? '');
    if (rate == null || rate <= 0) {
      showError(
        context,
        ArgumentError('أدخل سعر صرف صحيحاً أكبر من صفر لـ${currency.nameAr}'),
      );
      return;
    }
    try {
      db.saveCurrencyRate(currency.code, rate);
      setState(() {});
      showOk(context, 'تم حفظ سعر صرف ${currency.nameAr}');
    } catch (e) {
      showError(context, e);
    }
  }

  // ---------- general options ----------

  List<Widget> _generalFields() {
    return [
      for (final (key, label, subtitle) in _toggles)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          subtitle: subtitle.isEmpty
              ? null
              : Text(
                  subtitle,
                  style:
                      (key == 'allow_cash_overdraft' ||
                          key == 'allow_negative_stock')
                      ? TextStyle(color: Colors.red.shade700)
                      : null,
                ),
          value: _flag(key),
          onChanged: (v) => _setFlag(key, v),
        ),
      const Divider(),
      const _SubTitle('الضريبة وباركود الميزان والإشعارات'),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: _taxPercent,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textDirection: TextDirection.ltr,
          decoration: fieldDeco('نسبة الضريبة الافتراضية %'),
        ),
      ),
      _textField(
        'scale_prefix',
        'بادئة باركود الميزان',
        textDirection: TextDirection.ltr,
      ),
      _textField(
        'scale_lengths',
        'أطوال مقاطع باركود الميزان',
        hint: 'مثال: 2,5,5',
        textDirection: TextDirection.ltr,
      ),
      _textField(
        'notify_country_code',
        'مفتاح الدولة للإشعارات',
        keyboardType: TextInputType.phone,
        textDirection: TextDirection.ltr,
      ),
      _textField(
        'notify_template',
        'قالب رسالة الإشعار',
        hint: 'استخدم {account} و{balance}',
        maxLines: 2,
      ),
      _saveButton('حفظ هذه الخيارات', _saveGeneralText),
    ];
  }

  void _saveGeneralText() {
    final taxBps = parsePercentToBps(_taxPercent.text);
    if (taxBps == null || taxBps < 0 || taxBps > 10000) {
      showError(context, ArgumentError('نسبة الضريبة بين 0 و100'));
      return;
    }
    final countryCode = _controllers['notify_country_code']!.text.trim();
    if (countryCode.isNotEmpty && !RegExp(r'^\+?\d+$').hasMatch(countryCode)) {
      showError(context, ArgumentError('مفتاح الدولة أرقام فقط'));
      return;
    }
    try {
      _saveKeys(_generalTextKeys);
      if (db.setting('default_tax_bps') != '$taxBps') {
        db.setSetting('default_tax_bps', '$taxBps');
      }
      setState(() {});
      showOk(context, 'تم حفظ الخيارات');
    } catch (e) {
      showError(context, e);
    }
  }

  // ---------- numbers and limits ----------

  List<Widget> _numberFields() {
    const ltr = TextDirection.ltr;
    return [
      _textField(
        'edit_lock_days',
        'أيام منع التعديل',
        hint: '0 = بلا منع',
        keyboardType: TextInputType.number,
        textDirection: ltr,
      ),
      _textField(
        'screen_decimals',
        'الخانات العشرية في الشاشات',
        keyboardType: TextInputType.number,
        textDirection: ltr,
      ),
      _textField(
        'report_decimals',
        'الخانات العشرية في التقارير',
        keyboardType: TextInputType.number,
        textDirection: ltr,
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: _commissionPercent,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textDirection: ltr,
          decoration: fieldDeco('نسبة العمولة %'),
        ),
      ),
      _textField(
        'font_scale_percent',
        'حجم الخط %',
        hint: '100 = الحجم الافتراضي',
        keyboardType: TextInputType.number,
        textDirection: ltr,
      ),
      _textField('debit_label', 'نص المدين في الكشوف', hint: 'مثال: عليكم'),
      _textField('credit_label', 'نص الدائن في الكشوف', hint: 'مثال: لكم'),
      _saveButton('حفظ الأرقام والحدود', _saveNumbers),
    ];
  }

  int? _intField(String key, int min, int max) {
    final value = int.tryParse(_controllers[key]!.text.trim());
    if (value == null || value < min || value > max) return null;
    return value;
  }

  void _saveNumbers() {
    if (_intField('edit_lock_days', 0, 36500) == null) {
      showError(context, ArgumentError('أيام منع التعديل رقم من 0 فأكثر'));
      return;
    }
    if (_intField('screen_decimals', 0, 6) == null ||
        _intField('report_decimals', 0, 6) == null) {
      showError(context, ArgumentError('الخانات العشرية بين 0 و6'));
      return;
    }
    if (_intField('font_scale_percent', 50, 200) == null) {
      showError(context, ArgumentError('حجم الخط بين 50 و200'));
      return;
    }
    final commissionBps = parsePercentToBps(_commissionPercent.text);
    if (commissionBps == null || commissionBps < 0 || commissionBps > 10000) {
      showError(context, ArgumentError('نسبة العمولة بين 0 و100'));
      return;
    }
    if (_controllers['debit_label']!.text.trim().isEmpty ||
        _controllers['credit_label']!.text.trim().isEmpty) {
      showError(context, ArgumentError('نصا المدين والدائن مطلوبان'));
      return;
    }
    try {
      _saveKeys(_numberKeys);
      if (db.setting('commission_bps') != '$commissionBps') {
        db.setSetting('commission_bps', '$commissionBps');
      }
      setState(() {});
      showOk(context, 'تم حفظ الأرقام والحدود');
    } catch (e) {
      showError(context, e);
    }
  }

  // ---------- default accounts ----------

  List<Widget> _defaultAccountFields() {
    final accounts = db
        .accounts(withBalances: false)
        .where((a) => !a.isGroup)
        .toList();
    return [
      const Text('تُحفظ اختيارات الحسابات فور تغييرها.'),
      const SizedBox(height: 12),
      for (final (key, label) in _defaultAccounts)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DropdownButtonFormField<String>(
            value: accounts.any((a) => a.code == db.setting(key))
                ? db.setting(key)
                : null,
            decoration: fieldDeco(label),
            hint: const Text('اختر حساباً'),
            items: [
              for (final a in accounts)
                DropdownMenuItem(
                  value: a.code,
                  child: Text('${a.code} — ${a.nameAr}'),
                ),
            ],
            onChanged: (v) {
              if (v == null) return;
              try {
                db.setSetting(key, v);
                setState(() {});
              } catch (e) {
                showError(context, e);
              }
            },
          ),
        ),
    ];
  }

  // ---------- shifts ----------

  List<Widget> _shiftFields() {
    final shifts = db.shifts();
    return [
      if (shifts.isEmpty) const Text('لا توجد ورديات بعد.'),
      for (final shift in shifts)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            shift.isActive
                ? Icons.schedule_outlined
                : Icons.schedule_send_outlined,
          ),
          title: Text(shift.name),
          subtitle: Text(
            'من ${shift.fromTime} إلى ${shift.toTime}'
            '${shift.overtime ? ' • خارج دوام' : ''}'
            '${shift.isActive ? '' : ' • غير نشطة'}',
          ),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () => _editShift(shift),
        ),
      const SizedBox(height: 8),
      FilledButton.tonalIcon(
        onPressed: () => _editShift(null),
        icon: const Icon(Icons.add),
        label: const Text('إضافة وردية'),
      ),
    ];
  }

  TimeOfDay _parseTime(String value, TimeOfDay fallback) {
    final parts = value.split(':');
    if (parts.length != 2) return fallback;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return fallback;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return fallback;
    return TimeOfDay(hour: hour, minute: minute);
  }

  String _formatTime(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';

  Future<void> _editShift(ShiftInfo? shift) async {
    final nameController = TextEditingController(text: shift?.name ?? '');
    var fromTime = _parseTime(
      shift?.fromTime ?? '',
      const TimeOfDay(hour: 7, minute: 0),
    );
    var toTime = _parseTime(
      shift?.toTime ?? '',
      const TimeOfDay(hour: 15, minute: 0),
    );
    var overtime = shift?.overtime ?? false;
    var isActive = shift?.isActive ?? true;
    String? error;

    Future<void> pickTime(
      BuildContext ctx,
      TimeOfDay initial,
      ValueChanged<TimeOfDay> onPicked,
    ) async {
      final picked = await showTimePicker(context: ctx, initialTime: initial);
      if (picked != null) onPicked(picked);
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(shift == null ? 'إضافة وردية' : 'تعديل وردية'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: fieldDeco('اسم الوردية'),
                autofocus: true,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => pickTime(
                        ctx,
                        fromTime,
                        (t) => setDialogState(() => fromTime = t),
                      ),
                      icon: const Icon(Icons.login_outlined),
                      label: Text('من ${_formatTime(fromTime)}'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => pickTime(
                        ctx,
                        toTime,
                        (t) => setDialogState(() => toTime = t),
                      ),
                      icon: const Icon(Icons.logout_outlined),
                      label: Text('إلى ${_formatTime(toTime)}'),
                    ),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('خارج دوام'),
                value: overtime,
                onChanged: (v) => setDialogState(() => overtime = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('نشطة'),
                value: isActive,
                onChanged: (v) => setDialogState(() => isActive = v),
              ),
              if (error != null)
                Text(error!, style: TextStyle(color: Colors.red.shade700)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (nameController.text.trim().isEmpty) {
                  setDialogState(() => error = 'اسم الوردية مطلوب');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    final name = nameController.text.trim();
    nameController.dispose();
    if (saved != true || !mounted) return;
    try {
      db.saveShift(
        id: shift?.id,
        name: name,
        fromTime: _formatTime(fromTime),
        toTime: _formatTime(toTime),
        overtime: overtime,
        isActive: isActive,
      );
      setState(() {});
      showOk(context, 'تم حفظ الوردية');
    } catch (e) {
      showError(context, e);
    }
  }

  // ---------- jobs / branches / employees ----------

  List<Widget> _peopleFields() {
    final jobs = db.jobTypes();
    final branches = db.branches();
    final employees = db.employees();
    return [
      _SubTitle(
        'الوظائف',
        trailing: IconButton(
          tooltip: 'إضافة وظيفة',
          icon: const Icon(Icons.add),
          onPressed: () => _addNamed(
            title: 'إضافة وظيفة',
            label: 'اسم الوظيفة',
            onSave: db.saveJobType,
          ),
        ),
      ),
      if (jobs.isEmpty)
        const Text('لا توجد وظائف بعد.')
      else
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final job in jobs) Chip(label: Text(job.name))],
        ),
      _SubTitle(
        'الفروع',
        trailing: IconButton(
          tooltip: 'إضافة فرع',
          icon: const Icon(Icons.add),
          onPressed: () => _addNamed(
            title: 'إضافة فرع',
            label: 'اسم الفرع',
            onSave: db.saveBranch,
          ),
        ),
      ),
      if (branches.isEmpty)
        const Text('لا توجد فروع بعد.')
      else
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final branch in branches) Chip(label: Text(branch.name)),
          ],
        ),
      _SubTitle(
        'الموظفون',
        trailing: IconButton(
          tooltip: 'إضافة موظف',
          icon: const Icon(Icons.person_add_outlined),
          onPressed: _addEmployee,
        ),
      ),
      if (employees.isEmpty) const Text('لا يوجد موظفون بعد.'),
      for (final employee in employees)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.badge_outlined),
          title: Text(employee.name),
          subtitle: Text(
            [
              if (employee.jobName.isNotEmpty) employee.jobName,
              if (employee.branchName.isNotEmpty) employee.branchName,
              'حساب المرتبات: ${employee.salaryAccountCode}',
            ].join(' • '),
          ),
        ),
    ];
  }

  Future<void> _addNamed({
    required String title,
    required String label,
    required String Function(String name) onSave,
  }) async {
    final controller = TextEditingController();
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                decoration: fieldDeco(label),
                autofocus: true,
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error!, style: TextStyle(color: Colors.red.shade700)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (controller.text.trim().isEmpty) {
                  setDialogState(() => error = '$label مطلوب');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    final name = controller.text.trim();
    controller.dispose();
    if (saved != true || !mounted) return;
    try {
      onSave(name);
      setState(() {});
      showOk(context, 'تم الحفظ');
    } catch (e) {
      showError(context, e);
    }
  }

  Future<void> _addEmployee() async {
    final jobs = db.jobTypes();
    final branches = db.branches();
    final accounts = db
        .accounts(withBalances: false)
        .where((a) => !a.isGroup)
        .toList();
    final nameController = TextEditingController();
    String? jobId = jobs.firstOrNull?.id;
    String? branchId = branches.firstOrNull?.id;
    String? salaryAccount = accounts.any((a) => a.code == Acc.operatingExpense)
        ? Acc.operatingExpense
        : accounts.firstOrNull?.code;
    String? error;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('إضافة موظف'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: fieldDeco('اسم الموظف'),
                  autofocus: true,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  value: jobId,
                  decoration: fieldDeco('الوظيفة'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('بدون وظيفة'),
                    ),
                    for (final job in jobs)
                      DropdownMenuItem<String?>(
                        value: job.id,
                        child: Text(job.name),
                      ),
                  ],
                  onChanged: (v) => setDialogState(() => jobId = v),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  value: branchId,
                  decoration: fieldDeco('الفرع'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('بدون فرع'),
                    ),
                    for (final branch in branches)
                      DropdownMenuItem<String?>(
                        value: branch.id,
                        child: Text(branch.name),
                      ),
                  ],
                  onChanged: (v) => setDialogState(() => branchId = v),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: salaryAccount,
                  decoration: fieldDeco('حساب المرتبات'),
                  hint: const Text('اختر حساباً'),
                  items: [
                    for (final a in accounts)
                      DropdownMenuItem(
                        value: a.code,
                        child: Text('${a.code} — ${a.nameAr}'),
                      ),
                  ],
                  onChanged: (v) => setDialogState(() => salaryAccount = v),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: TextStyle(color: Colors.red.shade700)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (nameController.text.trim().isEmpty) {
                  setDialogState(() => error = 'اسم الموظف مطلوب');
                  return;
                }
                if (salaryAccount == null) {
                  setDialogState(() => error = 'اختر حساب المرتبات');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    final name = nameController.text.trim();
    nameController.dispose();
    if (saved != true || !mounted || salaryAccount == null) return;
    try {
      db.saveEmployee(
        name: name,
        jobId: jobId,
        branchId: branchId,
        salaryAccountCode: salaryAccount!,
      );
      setState(() {});
      showOk(context, 'تمت إضافة الموظف');
    } catch (e) {
      showError(context, e);
    }
  }
}

class _SubTitle extends StatelessWidget {
  const _SubTitle(this.text, {this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}
