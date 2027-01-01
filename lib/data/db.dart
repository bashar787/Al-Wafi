import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../core/accounting.dart';
import 'models.dart';

String newUuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String h(int i) => b[i].toRadixString(16).padLeft(2, '0');
  return '${h(0)}${h(1)}${h(2)}${h(3)}-${h(4)}${h(5)}-${h(6)}${h(7)}-'
      '${h(8)}${h(9)}-${h(10)}${h(11)}${h(12)}${h(13)}${h(14)}${h(15)}';
}

String todayIso() {
  final n = DateTime.now();
  return '${n.year.toString().padLeft(4, '0')}-'
      '${n.month.toString().padLeft(2, '0')}-'
      '${n.day.toString().padLeft(2, '0')}';
}

String _nowIso() => DateTime.now().toIso8601String();

class AlWafiDb {
  AlWafiDb._(this.dbPath, this.backupDir);

  final String dbPath;
  final String backupDir;
  late Database _db;
  bool _inTx = false;

  static AlWafiDb openAt(String dbPath, String backupDir) {
    Directory(p.dirname(dbPath)).createSync(recursive: true);
    Directory(backupDir).createSync(recursive: true);
    final repo = AlWafiDb._(dbPath, backupDir);
    repo._open();
    repo._migrateAndSeed();
    return repo;
  }

  void _open() {
    _db = sqlite3.open(dbPath);
    _db.execute('PRAGMA journal_mode=WAL;');
    _db.execute('PRAGMA foreign_keys=ON;');
    _db.execute('PRAGMA synchronous=FULL;');
    _db.execute('PRAGMA busy_timeout=5000;');
  }

  void close() => _db.close();

  T _tx<T>(T Function() body) {
    if (_inTx) return body();
    _db.execute('BEGIN IMMEDIATE');
    _inTx = true;
    try {
      final r = body();
      _db.execute('COMMIT');
      _inTx = false;
      return r;
    } catch (e) {
      _db.execute('ROLLBACK');
      _inTx = false;
      rethrow;
    }
  }

  void _migrateAndSeed() {
    _db.execute('''
CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS currencies(
  code TEXT PRIMARY KEY, name_ar TEXT NOT NULL, symbol TEXT NOT NULL,
  rate_scaled INTEGER NOT NULL, is_base INTEGER NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS accounts(
  id TEXT PRIMARY KEY, code TEXT NOT NULL UNIQUE, name_ar TEXT NOT NULL,
  type TEXT NOT NULL, parent_code TEXT NOT NULL DEFAULT '',
  is_group INTEGER NOT NULL DEFAULT 0,
  manual_no TEXT NOT NULL DEFAULT '', rank INTEGER NOT NULL DEFAULT 0,
  level INTEGER NOT NULL DEFAULT 1, pricing_level TEXT NOT NULL DEFAULT '',
  linked_type TEXT NOT NULL DEFAULT '', branch_name TEXT NOT NULL DEFAULT '',
  group_name TEXT NOT NULL DEFAULT '', phone TEXT NOT NULL DEFAULT '',
  address TEXT NOT NULL DEFAULT '', min_balance_minor INTEGER NOT NULL DEFAULT 0,
  max_balance_minor INTEGER NOT NULL DEFAULT 0, notes TEXT NOT NULL DEFAULT '',
  is_stopped INTEGER NOT NULL DEFAULT 0,
  show_in_financial INTEGER NOT NULL DEFAULT 1,
  commission_bps INTEGER NOT NULL DEFAULT 0,
  active_currencies TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS parties(
  id TEXT PRIMARY KEY, kind TEXT NOT NULL, name TEXT NOT NULL,
  phone TEXT NOT NULL DEFAULT '', address TEXT NOT NULL DEFAULT '',
  credit_limit_minor INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS item_groups(
  id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE);
CREATE TABLE IF NOT EXISTS warehouses(
  id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE);
CREATE TABLE IF NOT EXISTS items(
  id TEXT PRIMARY KEY, name TEXT NOT NULL, barcode TEXT NOT NULL DEFAULT '',
  group_id TEXT REFERENCES item_groups(id),
  unit_name TEXT NOT NULL DEFAULT 'حبة',
  sale_price_minor INTEGER NOT NULL DEFAULT 0,
  wholesale_price_minor INTEGER NOT NULL DEFAULT 0,
  purchase_price_minor INTEGER NOT NULL DEFAULT 0,
  min_qty_milli INTEGER NOT NULL DEFAULT 0,
  image_path TEXT NOT NULL DEFAULT '', expiry_date TEXT NOT NULL DEFAULT '',
  serial_no TEXT NOT NULL DEFAULT '',
  name_en TEXT NOT NULL DEFAULT '', item_no TEXT NOT NULL DEFAULT '',
  extra_barcodes TEXT NOT NULL DEFAULT '',
  sale_currency TEXT NOT NULL DEFAULT 'YER',
  purchase_currency TEXT NOT NULL DEFAULT 'YER',
  stock_currency TEXT NOT NULL DEFAULT 'YER',
  min_sale_price_minor INTEGER NOT NULL DEFAULT 0,
  max_sale_price_minor INTEGER NOT NULL DEFAULT 0,
  special_price_minor INTEGER NOT NULL DEFAULT 0,
  shelf TEXT NOT NULL DEFAULT '', commission_bps INTEGER NOT NULL DEFAULT 0,
  reorder_qty_milli INTEGER NOT NULL DEFAULT 0,
  item_type TEXT NOT NULL DEFAULT 'goods',
  is_scale INTEGER NOT NULL DEFAULT 0, grade TEXT NOT NULL DEFAULT 'normal',
  allow_below_cost INTEGER NOT NULL DEFAULT 0,
  allow_negative INTEGER NOT NULL DEFAULT 0,
  expiry_alert_days INTEGER NOT NULL DEFAULT 0,
  is_stopped INTEGER NOT NULL DEFAULT 0,
  default_qty_milli INTEGER NOT NULL DEFAULT 1000,
  profit_bps INTEGER NOT NULL DEFAULT 0,
  max_profit_bps INTEGER NOT NULL DEFAULT 0,
  max_discount_bps INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS stock_balances(
  item_id TEXT NOT NULL REFERENCES items(id),
  warehouse_id TEXT NOT NULL REFERENCES warehouses(id),
  qty_milli INTEGER NOT NULL DEFAULT 0,
  avg_cost_minor INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY(item_id, warehouse_id));
CREATE TABLE IF NOT EXISTS documents(
  id TEXT PRIMARY KEY, kind TEXT NOT NULL, number TEXT NOT NULL UNIQUE,
  date TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'draft',
  party_id TEXT REFERENCES parties(id),
  warehouse_id TEXT REFERENCES warehouses(id),
  currency_code TEXT NOT NULL DEFAULT 'YER',
  rate_scaled INTEGER NOT NULL DEFAULT $rateScale,
  on_credit INTEGER NOT NULL DEFAULT 0,
  cash_account_code TEXT NOT NULL DEFAULT '${Acc.cash}',
  gross_minor INTEGER NOT NULL DEFAULT 0,
  discount_minor INTEGER NOT NULL DEFAULT 0,
  tax_bps INTEGER NOT NULL DEFAULT 0,
  tax_minor INTEGER NOT NULL DEFAULT 0,
  total_minor INTEGER NOT NULL DEFAULT 0,
  total_base_minor INTEGER NOT NULL DEFAULT 0,
  journal_id TEXT, notes TEXT NOT NULL DEFAULT '',
  reference_no TEXT NOT NULL DEFAULT '', paid_minor INTEGER NOT NULL DEFAULT 0,
  due_date TEXT NOT NULL DEFAULT '', check_no TEXT NOT NULL DEFAULT '',
  cost_center TEXT NOT NULL DEFAULT '', branch_name TEXT NOT NULL DEFAULT '',
  truck_no TEXT NOT NULL DEFAULT '', batch_no TEXT NOT NULL DEFAULT '',
  original_document_id TEXT, discount_bps INTEGER NOT NULL DEFAULT 0,
  extra_charges_minor INTEGER NOT NULL DEFAULT 0,
  created_by TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL, updated_at TEXT NOT NULL, posted_at TEXT);
CREATE TABLE IF NOT EXISTS document_lines(
  id TEXT PRIMARY KEY,
  document_id TEXT NOT NULL REFERENCES documents(id) ON DELETE CASCADE,
  item_id TEXT NOT NULL REFERENCES items(id),
  qty_milli INTEGER NOT NULL, unit_price_minor INTEGER NOT NULL,
  line_total_minor INTEGER NOT NULL, cost_minor INTEGER NOT NULL DEFAULT 0,
  unit_name TEXT NOT NULL DEFAULT '', unit_qty_milli INTEGER NOT NULL DEFAULT 0,
  unit_factor_milli INTEGER NOT NULL DEFAULT 1000,
  bonus_qty_milli INTEGER NOT NULL DEFAULT 0,
  notes TEXT NOT NULL DEFAULT '');
CREATE TABLE IF NOT EXISTS vouchers(
  id TEXT PRIMARY KEY, kind TEXT NOT NULL, number TEXT NOT NULL UNIQUE,
  date TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'posted',
  party_id TEXT REFERENCES parties(id),
  amount_minor INTEGER NOT NULL, currency_code TEXT NOT NULL DEFAULT 'YER',
  rate_scaled INTEGER NOT NULL DEFAULT $rateScale,
  amount_base_minor INTEGER NOT NULL,
  cash_account_code TEXT NOT NULL, other_account_code TEXT NOT NULL,
  journal_id TEXT, notes TEXT NOT NULL DEFAULT '',
  reference_no TEXT NOT NULL DEFAULT '',
  due_date TEXT NOT NULL DEFAULT '', check_no TEXT NOT NULL DEFAULT '',
  invoice_no TEXT NOT NULL DEFAULT '', cost_center TEXT NOT NULL DEFAULT '',
  branch_name TEXT NOT NULL DEFAULT '', payer_name TEXT NOT NULL DEFAULT '',
  created_by TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS journals(
  id TEXT PRIMARY KEY, number TEXT NOT NULL UNIQUE, date TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'posted', source_type TEXT NOT NULL,
  source_id TEXT, memo TEXT NOT NULL DEFAULT '',
  reversal_of TEXT, cost_center TEXT NOT NULL DEFAULT '',
  branch_name TEXT NOT NULL DEFAULT '', reference_no TEXT NOT NULL DEFAULT '',
  journal_type TEXT NOT NULL DEFAULT 'daily',
  created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS journal_lines(
  id TEXT PRIMARY KEY,
  journal_id TEXT NOT NULL REFERENCES journals(id) ON DELETE CASCADE,
  account_code TEXT NOT NULL, debit_minor INTEGER NOT NULL DEFAULT 0,
  credit_minor INTEGER NOT NULL DEFAULT 0,
  party_id TEXT REFERENCES parties(id), memo TEXT NOT NULL DEFAULT '',
  currency_code TEXT NOT NULL DEFAULT 'YER',
  rate_scaled INTEGER NOT NULL DEFAULT $rateScale,
  debit_foreign_minor INTEGER NOT NULL DEFAULT 0,
  credit_foreign_minor INTEGER NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS stock_movements(
  id TEXT PRIMARY KEY, date TEXT NOT NULL,
  item_id TEXT NOT NULL REFERENCES items(id),
  warehouse_id TEXT NOT NULL REFERENCES warehouses(id),
  qty_milli INTEGER NOT NULL, unit_cost_minor INTEGER NOT NULL DEFAULT 0,
  source_type TEXT NOT NULL, source_id TEXT,
  created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS counters(name TEXT PRIMARY KEY, value INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS users(
  id TEXT PRIMARY KEY, name TEXT NOT NULL, role TEXT NOT NULL,
  is_active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS audit_log(
  id TEXT PRIMARY KEY, created_at TEXT NOT NULL, actor TEXT NOT NULL,
  action TEXT NOT NULL, entity TEXT NOT NULL, entity_id TEXT,
  details TEXT NOT NULL DEFAULT '');
CREATE TABLE IF NOT EXISTS outbox(
  id TEXT PRIMARY KEY, created_at TEXT NOT NULL, entity TEXT NOT NULL,
  entity_id TEXT NOT NULL, op TEXT NOT NULL, payload TEXT NOT NULL DEFAULT '{}',
  synced_at TEXT);
CREATE TABLE IF NOT EXISTS branches(id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE);
CREATE TABLE IF NOT EXISTS shifts(
  id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE, from_time TEXT NOT NULL DEFAULT '',
  to_time TEXT NOT NULL DEFAULT '', overtime INTEGER NOT NULL DEFAULT 0,
  is_active INTEGER NOT NULL DEFAULT 1);
CREATE TABLE IF NOT EXISTS job_types(id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE);
CREATE TABLE IF NOT EXISTS employees(
  id TEXT PRIMARY KEY, name TEXT NOT NULL,
  job_id TEXT REFERENCES job_types(id), branch_id TEXT REFERENCES branches(id),
  salary_account_code TEXT NOT NULL DEFAULT '${Acc.operatingExpense}',
  created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS item_units(
  id TEXT PRIMARY KEY, item_id TEXT NOT NULL REFERENCES items(id) ON DELETE CASCADE,
  unit_name TEXT NOT NULL, factor_milli INTEGER NOT NULL DEFAULT 1000,
  purchase_price_minor INTEGER NOT NULL DEFAULT 0,
  min_sale_price_minor INTEGER NOT NULL DEFAULT 0,
  sale_price_minor INTEGER NOT NULL DEFAULT 0,
  wholesale_price_minor INTEGER NOT NULL DEFAULT 0,
  special_price_minor INTEGER NOT NULL DEFAULT 0,
  max_sale_price_minor INTEGER NOT NULL DEFAULT 0,
  barcode TEXT NOT NULL DEFAULT '', extra_barcodes TEXT NOT NULL DEFAULT '',
  for_stock INTEGER NOT NULL DEFAULT 1, for_purchase INTEGER NOT NULL DEFAULT 1,
  for_sale INTEGER NOT NULL DEFAULT 1,
  UNIQUE(item_id, unit_name));
CREATE INDEX IF NOT EXISTS idx_doc_date ON documents(date, kind, status);
CREATE INDEX IF NOT EXISTS idx_doc_party ON documents(party_id);
CREATE INDEX IF NOT EXISTS idx_jl_account ON journal_lines(account_code);
CREATE INDEX IF NOT EXISTS idx_jl_party ON journal_lines(party_id);
CREATE INDEX IF NOT EXISTS idx_journal_date ON journals(date, status);
CREATE INDEX IF NOT EXISTS idx_stock_item ON stock_movements(item_id, date);
CREATE INDEX IF NOT EXISTS idx_items_barcode ON items(barcode);
CREATE INDEX IF NOT EXISTS idx_items_name ON items(name);
CREATE INDEX IF NOT EXISTS idx_parties_name ON parties(name);
''');
    _tx(() {
      final seeded = _setting('schema_version');
      if (seeded != null) return;
      _setSetting('schema_version', '1');
      _setSetting('company_name', '');
      _setSetting('company_phone', '');
      _setSetting('company_address', '');
      _setSetting('base_currency', 'YER');
      _setSetting('default_tax_bps', '0');
      _setSetting('allow_negative_stock', '0');
      _setSetting('current_user', 'مدير النظام');
      const defaults = <String, String>{
        'header_ar_1': '',
        'header_ar_2': '',
        'header_ar_3': '',
        'header_en_1': '',
        'header_en_2': '',
        'header_en_3': '',
        'company_building': '',
        'company_district': '',
        'company_country': '',
        'company_cr': '',
        'company_street': '',
        'company_city': '',
        'company_other_id': '',
        'company_postal': '',
        'company_extra_phone': '',
        'company_authority': '',
        'company_governorate': '',
        'logo_path': '',
        'header_image_path': '',
        'footer_image_path': '',
        'stamp_image_path': '',
        'watermark_opacity': '15',
        'update_purchase_price': '1',
        'last_purchase_in_sale': '1',
        'last_supplier_price': '1',
        'last_customer_price': '1',
        'update_sale_price_from_purchase': '1',
        'unify_cost_across_warehouses': '1',
        'show_warehouse_cashier': '1',
        'statement_totals': '1',
        'auto_price_units': '1',
        'decimal_small_unit': '1',
        'search_any_word': '1',
        'show_qty_all_units': '1',
        'edit_lock_days': '0',
        'multi_currency': '1',
        'debit_label': 'عليكم',
        'credit_label': 'لكم',
        'round_on_total': '0',
        'screen_decimals': '2',
        'report_decimals': '2',
        'reference_in_reports': '1',
        'allow_cash_overdraft': '0',
        'allow_below_cost': '0',
        'allow_negative_stock': '0',
        'commission_bps': '0',
        'branch_scoped_lists': '0',
        'clear_after_save': '1',
        'fraction_qty_display': '0',
        'font_scale_percent': '100',
        'vat_enabled': '0',
        'price_includes_tax': '0',
        'expiry_enabled': '0',
        'item_images': '0',
        'scale_barcode': '0',
        'scale_prefix': '',
        'scale_lengths': '',
        'serial_enabled': '0',
        'pharmacy_mode': '0',
        'hotel_mode': '0',
        'cold_store_mode': '0',
        'exchange_vouchers': '0',
        'einvoice_qr': '0',
        'notify_receipt_payment': '0',
        'notify_country_code': '967',
        'notify_template': 'حسابكم: {account} الرصيد: {balance}',
        'acc_customers': Acc.receivables,
        'acc_suppliers': Acc.payables,
        'acc_cash': Acc.cash,
        'acc_bank': Acc.bank,
        'acc_inventory': Acc.inventory,
        'acc_drivers': Acc.operatingExpense,
        'acc_salaries_payable': Acc.payables,
        'acc_salespersons': Acc.operatingExpense,
        'show_only_stocked_items': '0',
      };
      defaults.forEach(_setSetting);
      _db.execute(
        "INSERT INTO currencies VALUES('YER','ريال يمني','ر.ي',$rateScale,1),"
        "('USD','دولار أمريكي','\$',0,0),"
        "('SAR','ريال سعودي','ر.س',0,0)",
      );
      const chart = <List<Object>>[
        ['1000', 'الأصول', 'asset', '', 1],
        ['1010', 'أصول ثابتة', 'asset', '1000', 1],
        ['1011', 'وسائل نقل', 'asset', '1010', 0],
        ['1012', 'أجهزة ومعدات', 'asset', '1010', 0],
        ['1013', 'أثاث ومفروشات', 'asset', '1010', 0],
        ['1014', 'أصول ثابتة أخرى', 'asset', '1010', 0],
        ['1020', 'أصول متداولة', 'asset', '1000', 1],
        [Acc.cash, 'الصندوق', 'asset', '1020', 0],
        [Acc.bank, 'البنك', 'asset', '1020', 0],
        [Acc.receivables, 'ذمم العملاء', 'asset', '1020', 0],
        [Acc.inventory, 'المخزون', 'asset', '1020', 0],
        [Acc.taxInput, 'ضريبة مدخلات', 'asset', '1020', 0],
        ['2000', 'الخصوم', 'liability', '', 1],
        [Acc.payables, 'ذمم الموردين', 'liability', '2000', 0],
        [Acc.taxPayable, 'ضريبة مستحقة', 'liability', '2000', 0],
        ['3000', 'حقوق الملكية', 'equity', '', 1],
        [Acc.capital, 'رأس المال', 'equity', '3000', 0],
        [Acc.openingEquity, 'أرصدة افتتاحية', 'equity', '3000', 0],
        ['4000', 'الإيرادات', 'revenue', '', 1],
        [Acc.salesRevenue, 'إيرادات المبيعات', 'revenue', '4000', 0],
        [Acc.salesDiscount, 'خصم مسموح به', 'revenue', '4000', 0],
        [Acc.purchaseDiscount, 'خصم مكتسب', 'revenue', '4000', 0],
        ['5000', 'المصروفات', 'expense', '', 1],
        [Acc.cogs, 'تكلفة البضاعة المباعة', 'expense', '5000', 0],
        [Acc.operatingExpense, 'مصروفات تشغيلية', 'expense', '5000', 0],
      ];
      for (final a in chart) {
        _db.execute(
          'INSERT INTO accounts(id,code,name_ar,type,parent_code,is_group,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?)',
          [newUuid(), a[0], a[1], a[2], a[3], a[4], _nowIso(), _nowIso()],
        );
      }
      _db.execute('INSERT INTO warehouses(id,name) VALUES(?,?)', [
        newUuid(),
        'المخزن الرئيسي',
      ]);
      _db.execute('INSERT INTO branches(id,name) VALUES(?,?)', [
        newUuid(),
        'الفرع الرئيسي',
      ]);
      for (final sh in [
        ['وردية صباحية', '07:00', '15:00'],
        ['وردية مسائية', '15:00', '23:00'],
        ['وردية ليلية', '23:00', '07:00'],
      ]) {
        _db.execute(
          'INSERT INTO shifts(id,name,from_time,to_time,overtime,is_active) VALUES(?,?,?,?,0,1)',
          [newUuid(), sh[0], sh[1], sh[2]],
        );
      }
      for (final job in ['مبيعات', 'عامل']) {
        _db.execute('INSERT INTO job_types(id,name) VALUES(?,?)', [
          newUuid(),
          job,
        ]);
      }
      _db.execute(
        'INSERT INTO users(id,name,role,is_active,created_at) VALUES(?,?,?,?,?)',
        [newUuid(), 'مدير النظام', 'admin', 1, _nowIso()],
      );
      _audit('تهيئة', 'system', null, 'إنشاء قاعدة بيانات الوافي');
    });
  }

  // ---------- settings / audit / outbox ----------
  String? _setting(String key) {
    final rs = _db.select('SELECT value FROM settings WHERE key=?', [key]);
    return rs.isEmpty ? null : rs.first['value'] as String;
  }

  String setting(String key, [String fallback = '']) =>
      _setting(key) ?? fallback;

  void _setSetting(String key, String value) {
    _db.execute(
      'INSERT INTO settings(key,value) VALUES(?,?) '
      'ON CONFLICT(key) DO UPDATE SET value=excluded.value',
      [key, value],
    );
  }

  void setSetting(String key, String value) => _tx(() {
    _setSetting(key, value);
    _audit('تعديل إعداد', 'settings', key, value);
    _outbox('settings', key, 'update', {'key': key, 'value': value});
  });

  bool get allowNegativeStock => setting('allow_negative_stock') == '1';
  String get currentUser => setting('current_user', 'مدير النظام');

  void _audit(String action, String entity, String? entityId, String details) {
    _db.execute(
      'INSERT INTO audit_log(id,created_at,actor,action,entity,entity_id,details) VALUES(?,?,?,?,?,?,?)',
      [newUuid(), _nowIso(), currentUser, action, entity, entityId, details],
    );
  }

  void _outbox(
    String entity,
    String entityId,
    String op, [
    Map<String, Object?> payload = const {},
  ]) {
    _db.execute(
      'INSERT INTO outbox(id,created_at,entity,entity_id,op,payload) VALUES(?,?,?,?,?,?)',
      [newUuid(), _nowIso(), entity, entityId, op, jsonEncode(payload)],
    );
  }

  List<AuditRecord> auditLog({int limit = 200}) {
    final rs = _db.select(
      'SELECT * FROM audit_log ORDER BY created_at DESC LIMIT ?',
      [limit],
    );
    return rs
        .map(
          (r) => AuditRecord(
            createdAt: r['created_at'] as String,
            actor: r['actor'] as String,
            action: r['action'] as String,
            entity: r['entity'] as String,
            details: r['details'] as String,
          ),
        )
        .toList();
  }

  String _nextNumber(String counter, String prefix) {
    final rs = _db.select('SELECT value FROM counters WHERE name=?', [counter]);
    final next = (rs.isEmpty ? 0 : rs.first['value'] as int) + 1;
    _db.execute(
      'INSERT INTO counters(name,value) VALUES(?,?) '
      'ON CONFLICT(name) DO UPDATE SET value=excluded.value',
      [counter, next],
    );
    return '$prefix-${next.toString().padLeft(5, '0')}';
  }

  // ---------- currencies ----------
  List<CurrencyInfo> currencies() {
    final rs = _db.select(
      'SELECT * FROM currencies ORDER BY is_base DESC, code',
    );
    return rs
        .map(
          (r) => CurrencyInfo(
            code: r['code'] as String,
            nameAr: r['name_ar'] as String,
            symbol: r['symbol'] as String,
            rateScaled: r['rate_scaled'] as int,
            isBase: (r['is_base'] as int) == 1,
          ),
        )
        .toList();
  }

  void saveCurrencyRate(String code, int rateScaled) {
    if (rateScaled < 0) throw ArgumentError('سعر الصرف لا يكون سالباً');
    _tx(() {
      _db.execute('UPDATE currencies SET rate_scaled=? WHERE code=?', [
        rateScaled,
        code,
      ]);
      _audit('سعر صرف', 'currencies', code, formatRateScaled(rateScaled));
      _outbox('currencies', code, 'update', {'rate_scaled': rateScaled});
    });
  }

  // ---------- accounts ----------
  List<AccountInfo> accounts({bool withBalances = true}) {
    final rs = _db.select('''
SELECT a.*, COALESCE((SELECT SUM(jl.debit_minor-jl.credit_minor)
  FROM journal_lines jl JOIN journals j ON j.id=jl.journal_id
  WHERE jl.account_code=a.code AND j.status IN ('posted','reversed')),0) AS balance
FROM accounts a ORDER BY a.code''');
    return rs
        .map(
          (r) => AccountInfo(
            id: r['id'] as String,
            code: r['code'] as String,
            nameAr: r['name_ar'] as String,
            type: r['type'] as String,
            parentCode: r['parent_code'] as String,
            isGroup: (r['is_group'] as int) == 1,
            balanceMinor: withBalances ? r['balance'] as int : 0,
            manualNo: (r['manual_no'] as String?) ?? '',
            rank: (r['rank'] as int?) ?? 0,
            level: (r['level'] as int?) ?? 1,
            pricingLevel: (r['pricing_level'] as String?) ?? '',
            linkedType: (r['linked_type'] as String?) ?? '',
            branchName: (r['branch_name'] as String?) ?? '',
            groupName: (r['group_name'] as String?) ?? '',
            phone: (r['phone'] as String?) ?? '',
            address: (r['address'] as String?) ?? '',
            minBalanceMinor: (r['min_balance_minor'] as int?) ?? 0,
            maxBalanceMinor: (r['max_balance_minor'] as int?) ?? 0,
            notes: (r['notes'] as String?) ?? '',
            isStopped: ((r['is_stopped'] as int?) ?? 0) == 1,
            showInFinancial: ((r['show_in_financial'] as int?) ?? 1) == 1,
          ),
        )
        .toList();
  }

  void addAccount({
    required String code,
    required String nameAr,
    required String type,
    String parentCode = '',
    bool isGroup = false,
    String manualNo = '',
    int rank = 0,
    String pricingLevel = '',
    String linkedType = '',
    String branchName = '',
    String groupName = '',
    String phone = '',
    String address = '',
    int minBalanceMinor = 0,
    int maxBalanceMinor = 0,
    String notes = '',
    bool isStopped = false,
  }) {
    if (code.trim().isEmpty || nameAr.trim().isEmpty) {
      throw ArgumentError('رمز الحساب واسمه مطلوبان');
    }
    _tx(() {
      final exists = _db.select('SELECT 1 FROM accounts WHERE code=?', [
        code.trim(),
      ]);
      if (exists.isNotEmpty) throw StateError('رمز الحساب موجود مسبقاً');
      final id = newUuid();
      var level = 1;
      if (parentCode.isNotEmpty) {
        final pr = _db.select('SELECT level FROM accounts WHERE code=?', [
          parentCode,
        ]);
        if (pr.isNotEmpty) level = (pr.first['level'] as int) + 1;
      }
      _db.execute(
        'INSERT INTO accounts(id,code,name_ar,type,parent_code,is_group,manual_no,rank,level,pricing_level,linked_type,branch_name,group_name,phone,address,min_balance_minor,max_balance_minor,notes,is_stopped,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        [
          id,
          code.trim(),
          nameAr.trim(),
          type,
          parentCode,
          isGroup ? 1 : 0,
          manualNo,
          rank,
          level,
          pricingLevel,
          linkedType,
          branchName,
          groupName,
          phone,
          address,
          minBalanceMinor,
          maxBalanceMinor,
          notes,
          isStopped ? 1 : 0,
          _nowIso(),
          _nowIso(),
        ],
      );
      _audit('إضافة حساب', 'accounts', id, '$code $nameAr');
      _outbox('accounts', id, 'create');
    });
  }

  int accountBalance(String code, {String? asOf}) {
    final rs = _db.select(
      '''
SELECT COALESCE(SUM(jl.debit_minor-jl.credit_minor),0) AS b
FROM journal_lines jl JOIN journals j ON j.id=jl.journal_id
WHERE jl.account_code=? AND j.status IN ('posted','reversed')
${asOf == null ? '' : 'AND j.date<=?'}''',
      asOf == null ? [code] : [code, asOf],
    );
    return rs.first['b'] as int;
  }

  // ---------- parties ----------
  List<Party> parties({String? kind, String search = ''}) {
    final rs = _db.select(
      '''
SELECT p.*,
 COALESCE((SELECT SUM(jl.debit_minor-jl.credit_minor)
   FROM journal_lines jl JOIN journals j ON j.id=jl.journal_id
   WHERE jl.party_id=p.id AND j.status IN ('posted','reversed')),0) AS balance
FROM parties p
WHERE (? IS NULL OR p.kind=? OR p.kind='both')
  AND (p.name LIKE ? OR p.phone LIKE ?)
ORDER BY p.name''',
      [kind, kind, '%$search%', '%$search%'],
    );
    return rs
        .map(
          (r) => Party(
            id: r['id'] as String,
            kind: r['kind'] as String,
            name: r['name'] as String,
            phone: r['phone'] as String,
            address: r['address'] as String,
            creditLimitMinor: r['credit_limit_minor'] as int,
            balanceMinor: r['balance'] as int,
          ),
        )
        .toList();
  }

  /// Creates or updates a party. [openingMinor] (base currency, positive =
  /// party owes us for customers / we owe supplier) applies on create only.
  String saveParty({
    String? id,
    required String kind,
    required String name,
    String phone = '',
    String address = '',
    int creditLimitMinor = 0,
    int openingMinor = 0,
  }) {
    if (name.trim().isEmpty) throw ArgumentError('اسم العميل/المورد مطلوب');
    return _tx(() {
      if (id == null) {
        final newId = newUuid();
        _db.execute(
          'INSERT INTO parties(id,kind,name,phone,address,credit_limit_minor,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?)',
          [
            newId,
            kind,
            name.trim(),
            phone,
            address,
            creditLimitMinor,
            _nowIso(),
            _nowIso(),
          ],
        );
        if (openingMinor != 0) {
          final lines = kind == 'supplier'
              ? [
                  JournalLineDraft(
                    accountCode: Acc.openingEquity,
                    debitMinor: openingMinor.abs(),
                  ),
                  JournalLineDraft(
                    accountCode: Acc.payables,
                    creditMinor: openingMinor.abs(),
                    partyId: newId,
                  ),
                ]
              : [
                  JournalLineDraft(
                    accountCode: Acc.receivables,
                    debitMinor: openingMinor.abs(),
                    partyId: newId,
                  ),
                  JournalLineDraft(
                    accountCode: Acc.openingEquity,
                    creditMinor: openingMinor.abs(),
                  ),
                ];
          _insertJournal(
            date: todayIso(),
            sourceType: 'opening_party',
            sourceId: newId,
            memo: 'رصيد افتتاحي: ${name.trim()}',
            lines: lines,
          );
        }
        _audit('إضافة طرف', 'parties', newId, name.trim());
        _outbox('parties', newId, 'create');
        return newId;
      }
      _db.execute(
        'UPDATE parties SET kind=?,name=?,phone=?,address=?,credit_limit_minor=?,updated_at=? WHERE id=?',
        [kind, name.trim(), phone, address, creditLimitMinor, _nowIso(), id],
      );
      _audit('تعديل طرف', 'parties', id, name.trim());
      _outbox('parties', id, 'update');
      return id;
    });
  }

  void deleteParty(String id) => _tx(() {
    final used = _db.select(
      'SELECT (SELECT COUNT(*) FROM documents WHERE party_id=?) + '
      '(SELECT COUNT(*) FROM journal_lines WHERE party_id=?) AS c',
      [id, id],
    );
    if ((used.first['c'] as int) > 0) {
      throw StateError('لا يمكن حذف طرف له عمليات؛ احتفظ به للسجل');
    }
    _db.execute('DELETE FROM parties WHERE id=?', [id]);
    _audit('حذف طرف', 'parties', id, '');
    _outbox('parties', id, 'delete');
  });

  // ---------- items / groups / warehouses ----------
  List<ItemGroup> itemGroups() {
    final rs = _db.select('SELECT * FROM item_groups ORDER BY name');
    return rs
        .map((r) => ItemGroup(id: r['id'] as String, name: r['name'] as String))
        .toList();
  }

  String saveItemGroup(String name) {
    if (name.trim().isEmpty) throw ArgumentError('اسم المجموعة مطلوب');
    return _tx(() {
      final existing = _db.select('SELECT id FROM item_groups WHERE name=?', [
        name.trim(),
      ]);
      if (existing.isNotEmpty) return existing.first['id'] as String;
      final id = newUuid();
      _db.execute('INSERT INTO item_groups(id,name) VALUES(?,?)', [
        id,
        name.trim(),
      ]);
      _audit('إضافة مجموعة أصناف', 'item_groups', id, name.trim());
      _outbox('item_groups', id, 'create');
      return id;
    });
  }

  List<Warehouse> warehouses() {
    final rs = _db.select('SELECT * FROM warehouses ORDER BY name');
    return rs
        .map((r) => Warehouse(id: r['id'] as String, name: r['name'] as String))
        .toList();
  }

  String saveWarehouse(String name) {
    if (name.trim().isEmpty) throw ArgumentError('اسم المخزن مطلوب');
    return _tx(() {
      final existing = _db.select('SELECT id FROM warehouses WHERE name=?', [
        name.trim(),
      ]);
      if (existing.isNotEmpty) return existing.first['id'] as String;
      final id = newUuid();
      _db.execute('INSERT INTO warehouses(id,name) VALUES(?,?)', [
        id,
        name.trim(),
      ]);
      _audit('إضافة مخزن', 'warehouses', id, name.trim());
      _outbox('warehouses', id, 'create');
      return id;
    });
  }

  List<ItemInfo> items({String search = '', int limit = 500}) {
    final rs = _db.select(
      '''
SELECT i.*, COALESCE(g.name,'') AS group_name,
 COALESCE((SELECT SUM(qty_milli) FROM stock_balances WHERE item_id=i.id),0) AS qty,
 COALESCE((SELECT CASE WHEN SUM(qty_milli)>0
   THEN SUM(qty_milli*avg_cost_minor)/SUM(qty_milli) ELSE 0 END
   FROM stock_balances WHERE item_id=i.id),0) AS avg_cost
FROM items i LEFT JOIN item_groups g ON g.id=i.group_id
WHERE i.name LIKE ? OR i.barcode LIKE ? OR i.name_en LIKE ? OR i.item_no LIKE ? OR i.extra_barcodes LIKE ?
ORDER BY i.name LIMIT ?''',
      ['%$search%', '%$search%', '%$search%', '%$search%', '%$search%', limit],
    );
    return rs.map(_itemFromRow).toList();
  }

  ItemInfo? itemByBarcode(String barcode) {
    final rs = _db.select(
      '''
SELECT i.*, COALESCE(g.name,'') AS group_name,
 COALESCE((SELECT SUM(qty_milli) FROM stock_balances WHERE item_id=i.id),0) AS qty,
 COALESCE((SELECT CASE WHEN SUM(qty_milli)>0
   THEN SUM(qty_milli*avg_cost_minor)/SUM(qty_milli) ELSE 0 END
   FROM stock_balances WHERE item_id=i.id),0) AS avg_cost
FROM items i LEFT JOIN item_groups g ON g.id=i.group_id
WHERE (i.barcode=? AND i.barcode<>'') OR i.extra_barcodes LIKE ? LIMIT 1''',
      [barcode, '%$barcode%'],
    );
    return rs.isEmpty ? null : _itemFromRow(rs.first);
  }

  ItemInfo _itemFromRow(Row r) => ItemInfo(
    id: r['id'] as String,
    name: r['name'] as String,
    barcode: r['barcode'] as String,
    groupId: r['group_id'] as String?,
    groupName: r['group_name'] as String,
    unitName: r['unit_name'] as String,
    salePriceMinor: r['sale_price_minor'] as int,
    wholesalePriceMinor: r['wholesale_price_minor'] as int,
    purchasePriceMinor: r['purchase_price_minor'] as int,
    minQtyMilli: r['min_qty_milli'] as int,
    qtyMilli: r['qty'] as int,
    avgCostMinor: r['avg_cost'] as int,
    nameEn: (r['name_en'] as String?) ?? '',
    itemNo: (r['item_no'] as String?) ?? '',
    extraBarcodes: (r['extra_barcodes'] as String?) ?? '',
    saleCurrency: (r['sale_currency'] as String?) ?? 'YER',
    purchaseCurrency: (r['purchase_currency'] as String?) ?? 'YER',
    minSalePriceMinor: (r['min_sale_price_minor'] as int?) ?? 0,
    maxSalePriceMinor: (r['max_sale_price_minor'] as int?) ?? 0,
    specialPriceMinor: (r['special_price_minor'] as int?) ?? 0,
    shelf: (r['shelf'] as String?) ?? '',
    itemType: (r['item_type'] as String?) ?? 'goods',
    isStopped: ((r['is_stopped'] as int?) ?? 0) == 1,
    allowBelowCost: ((r['allow_below_cost'] as int?) ?? 0) == 1,
    allowNegative: ((r['allow_negative'] as int?) ?? 0) == 1,
    defaultQtyMilli: (r['default_qty_milli'] as int?) ?? 1000,
    profitBps: (r['profit_bps'] as int?) ?? 0,
    expiryDate: (r['expiry_date'] as String?) ?? '',
  );

  String saveItem({
    String? id,
    required String name,
    String barcode = '',
    String? groupId,
    String unitName = 'حبة',
    int salePriceMinor = 0,
    int wholesalePriceMinor = 0,
    int purchasePriceMinor = 0,
    int minQtyMilli = 0,
    String nameEn = '',
    String itemNo = '',
    String extraBarcodes = '',
    String saleCurrency = 'YER',
    String purchaseCurrency = 'YER',
    int minSalePriceMinor = 0,
    int maxSalePriceMinor = 0,
    int specialPriceMinor = 0,
    String shelf = '',
    String itemType = 'goods',
    bool isStopped = false,
    bool allowBelowCost = false,
    bool allowNegative = false,
    int defaultQtyMilli = 1000,
    int profitBps = 0,
    String expiryDate = '',
  }) {
    if (name.trim().isEmpty) throw ArgumentError('اسم الصنف مطلوب');
    return _tx(() {
      if (barcode.trim().isNotEmpty) {
        final dup = _db.select(
          'SELECT id FROM items WHERE barcode=? AND id<>?',
          [barcode.trim(), id ?? ''],
        );
        if (dup.isNotEmpty) throw StateError('الباركود مستخدم لصنف آخر');
      }
      if (id == null) {
        final newId = newUuid();
        _db.execute(
          'INSERT INTO items(id,name,barcode,group_id,unit_name,sale_price_minor,wholesale_price_minor,purchase_price_minor,min_qty_milli,name_en,item_no,extra_barcodes,sale_currency,purchase_currency,min_sale_price_minor,max_sale_price_minor,special_price_minor,shelf,item_type,is_stopped,allow_below_cost,allow_negative,default_qty_milli,profit_bps,expiry_date,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
          [
            newId,
            name.trim(),
            barcode.trim(),
            groupId,
            unitName,
            salePriceMinor,
            wholesalePriceMinor,
            purchasePriceMinor,
            minQtyMilli,
            nameEn,
            itemNo,
            extraBarcodes,
            saleCurrency,
            purchaseCurrency,
            minSalePriceMinor,
            maxSalePriceMinor,
            specialPriceMinor,
            shelf,
            itemType,
            isStopped ? 1 : 0,
            allowBelowCost ? 1 : 0,
            allowNegative ? 1 : 0,
            defaultQtyMilli,
            profitBps,
            expiryDate,
            _nowIso(),
            _nowIso(),
          ],
        );
        _audit('إضافة صنف', 'items', newId, name.trim());
        _outbox('items', newId, 'create');
        return newId;
      }
      _db.execute(
        'UPDATE items SET name=?,barcode=?,group_id=?,unit_name=?,sale_price_minor=?,wholesale_price_minor=?,purchase_price_minor=?,min_qty_milli=?,name_en=?,item_no=?,extra_barcodes=?,sale_currency=?,purchase_currency=?,min_sale_price_minor=?,max_sale_price_minor=?,special_price_minor=?,shelf=?,item_type=?,is_stopped=?,allow_below_cost=?,allow_negative=?,default_qty_milli=?,profit_bps=?,expiry_date=?,updated_at=? WHERE id=?',
        [
          name.trim(),
          barcode.trim(),
          groupId,
          unitName,
          salePriceMinor,
          wholesalePriceMinor,
          purchasePriceMinor,
          minQtyMilli,
          nameEn,
          itemNo,
          extraBarcodes,
          saleCurrency,
          purchaseCurrency,
          minSalePriceMinor,
          maxSalePriceMinor,
          specialPriceMinor,
          shelf,
          itemType,
          isStopped ? 1 : 0,
          allowBelowCost ? 1 : 0,
          allowNegative ? 1 : 0,
          defaultQtyMilli,
          profitBps,
          expiryDate,
          _nowIso(),
          id,
        ],
      );
      _audit('تعديل صنف', 'items', id, name.trim());
      _outbox('items', id, 'update');
      return id;
    });
  }

  List<ItemUnit> itemUnits(String itemId) {
    final rs = _db.select(
      'SELECT * FROM item_units WHERE item_id=? ORDER BY factor_milli',
      [itemId],
    );
    return rs
        .map(
          (r) => ItemUnit(
            id: r['id'] as String,
            itemId: r['item_id'] as String,
            unitName: r['unit_name'] as String,
            factorMilli: r['factor_milli'] as int,
            purchasePriceMinor: r['purchase_price_minor'] as int,
            minSalePriceMinor: r['min_sale_price_minor'] as int,
            salePriceMinor: r['sale_price_minor'] as int,
            wholesalePriceMinor: r['wholesale_price_minor'] as int,
            specialPriceMinor: r['special_price_minor'] as int,
            maxSalePriceMinor: r['max_sale_price_minor'] as int,
            barcode: r['barcode'] as String,
            extraBarcodes: r['extra_barcodes'] as String,
            forStock: (r['for_stock'] as int) == 1,
            forPurchase: (r['for_purchase'] as int) == 1,
            forSale: (r['for_sale'] as int) == 1,
          ),
        )
        .toList();
  }

  String saveItemUnit({
    String? id,
    required String itemId,
    required String unitName,
    required int factorMilli,
    int purchasePriceMinor = 0,
    int minSalePriceMinor = 0,
    int salePriceMinor = 0,
    int wholesalePriceMinor = 0,
    int specialPriceMinor = 0,
    int maxSalePriceMinor = 0,
    String barcode = '',
    String extraBarcodes = '',
    bool forStock = true,
    bool forPurchase = true,
    bool forSale = true,
  }) {
    if (unitName.trim().isEmpty) throw ArgumentError('اسم الوحدة مطلوب');
    if (factorMilli <= 0) throw ArgumentError('معامل العبوة أكبر من صفر');
    return _tx(() {
      if (id == null) {
        final newId = newUuid();
        _db.execute(
          'INSERT INTO item_units(id,item_id,unit_name,factor_milli,purchase_price_minor,min_sale_price_minor,sale_price_minor,wholesale_price_minor,special_price_minor,max_sale_price_minor,barcode,extra_barcodes,for_stock,for_purchase,for_sale) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
          [
            newId,
            itemId,
            unitName.trim(),
            factorMilli,
            purchasePriceMinor,
            minSalePriceMinor,
            salePriceMinor,
            wholesalePriceMinor,
            specialPriceMinor,
            maxSalePriceMinor,
            barcode,
            extraBarcodes,
            forStock ? 1 : 0,
            forPurchase ? 1 : 0,
            forSale ? 1 : 0,
          ],
        );
        _audit('إضافة وحدة صنف', 'item_units', newId, unitName.trim());
        _outbox('item_units', newId, 'create');
        return newId;
      }
      _db.execute(
        'UPDATE item_units SET unit_name=?,factor_milli=?,purchase_price_minor=?,min_sale_price_minor=?,sale_price_minor=?,wholesale_price_minor=?,special_price_minor=?,max_sale_price_minor=?,barcode=?,extra_barcodes=?,for_stock=?,for_purchase=?,for_sale=? WHERE id=?',
        [
          unitName.trim(),
          factorMilli,
          purchasePriceMinor,
          minSalePriceMinor,
          salePriceMinor,
          wholesalePriceMinor,
          specialPriceMinor,
          maxSalePriceMinor,
          barcode,
          extraBarcodes,
          forStock ? 1 : 0,
          forPurchase ? 1 : 0,
          forSale ? 1 : 0,
          id,
        ],
      );
      _audit('تعديل وحدة صنف', 'item_units', id, unitName.trim());
      _outbox('item_units', id, 'update');
      return id;
    });
  }

  void deleteItemUnit(String id) => _tx(() {
    _db.execute('DELETE FROM item_units WHERE id=?', [id]);
    _audit('حذف وحدة صنف', 'item_units', id, '');
    _outbox('item_units', id, 'delete');
  });

  void deleteItem(String id) => _tx(() {
    final used = _db.select(
      'SELECT (SELECT COUNT(*) FROM document_lines WHERE item_id=?) + '
      '(SELECT COUNT(*) FROM stock_movements WHERE item_id=?) AS c',
      [id, id],
    );
    if ((used.first['c'] as int) > 0) {
      throw StateError('لا يمكن حذف صنف له حركات؛ احتفظ به للسجل');
    }
    _db.execute('DELETE FROM stock_balances WHERE item_id=?', [id]);
    _db.execute('DELETE FROM items WHERE id=?', [id]);
    _audit('حذف صنف', 'items', id, '');
    _outbox('items', id, 'delete');
  });

  ({int qtyMilli, int avgCostMinor}) stockOf(
    String itemId,
    String warehouseId,
  ) {
    final rs = _db.select(
      'SELECT qty_milli, avg_cost_minor FROM stock_balances WHERE item_id=? AND warehouse_id=?',
      [itemId, warehouseId],
    );
    if (rs.isEmpty) return (qtyMilli: 0, avgCostMinor: 0);
    return (
      qtyMilli: rs.first['qty_milli'] as int,
      avgCostMinor: rs.first['avg_cost_minor'] as int,
    );
  }

  void _applyStock({
    required String date,
    required String itemId,
    required String warehouseId,
    required int qtyDeltaMilli,
    required int unitCostMinor,
    required String sourceType,
    required String? sourceId,
  }) {
    final cur = stockOf(itemId, warehouseId);
    final newQty = cur.qtyMilli + qtyDeltaMilli;
    var newAvg = cur.avgCostMinor;
    if (qtyDeltaMilli > 0) {
      newAvg = weightedAverageCost(
        oldQtyMilli: cur.qtyMilli,
        oldAvgCostMinor: cur.avgCostMinor,
        inQtyMilli: qtyDeltaMilli,
        inUnitCostMinor: unitCostMinor,
      );
    }
    _db.execute(
      'INSERT INTO stock_balances(item_id,warehouse_id,qty_milli,avg_cost_minor) VALUES(?,?,?,?) '
      'ON CONFLICT(item_id,warehouse_id) DO UPDATE SET qty_milli=excluded.qty_milli, avg_cost_minor=excluded.avg_cost_minor',
      [itemId, warehouseId, newQty, newAvg],
    );
    _db.execute(
      'INSERT INTO stock_movements(id,date,item_id,warehouse_id,qty_milli,unit_cost_minor,source_type,source_id,created_at) VALUES(?,?,?,?,?,?,?,?,?)',
      [
        newUuid(),
        date,
        itemId,
        warehouseId,
        qtyDeltaMilli,
        unitCostMinor,
        sourceType,
        sourceId,
        _nowIso(),
      ],
    );
  }

  /// Opening stock: inventory in against opening equity.
  void addOpeningStock({
    required String itemId,
    required String warehouseId,
    required int qtyMilli,
    required int unitCostMinor,
    String? date,
  }) {
    if (qtyMilli <= 0) throw ArgumentError('الكمية يجب أن تكون أكبر من صفر');
    _tx(() {
      final d = date ?? todayIso();
      final value = lineTotalMinor(qtyMilli, unitCostMinor);
      _applyStock(
        date: d,
        itemId: itemId,
        warehouseId: warehouseId,
        qtyDeltaMilli: qtyMilli,
        unitCostMinor: unitCostMinor,
        sourceType: 'opening_stock',
        sourceId: itemId,
      );
      if (value > 0) {
        _insertJournal(
          date: d,
          sourceType: 'opening_stock',
          sourceId: itemId,
          memo: 'مخزون افتتاحي',
          lines: [
            JournalLineDraft(accountCode: Acc.inventory, debitMinor: value),
            JournalLineDraft(
              accountCode: Acc.openingEquity,
              creditMinor: value,
            ),
          ],
        );
      }
      _audit(
        'مخزون افتتاحي',
        'items',
        itemId,
        '${formatQtyMilli(qtyMilli)} × ${formatMinor(unitCostMinor)}',
      );
      _outbox('stock', itemId, 'opening');
    });
  }

  // ---------- users ----------
  List<UserRecord> users() {
    final rs = _db.select('SELECT * FROM users ORDER BY created_at');
    return rs
        .map(
          (r) => UserRecord(
            id: r['id'] as String,
            name: r['name'] as String,
            role: r['role'] as String,
            isActive: (r['is_active'] as int) == 1,
          ),
        )
        .toList();
  }

  String saveUser({String? id, required String name, required String role}) {
    if (name.trim().isEmpty) throw ArgumentError('اسم المستخدم مطلوب');
    return _tx(() {
      if (id == null) {
        final newId = newUuid();
        _db.execute(
          'INSERT INTO users(id,name,role,is_active,created_at) VALUES(?,?,?,1,?)',
          [newId, name.trim(), role, _nowIso()],
        );
        _audit('إضافة مستخدم', 'users', newId, name.trim());
        _outbox('users', newId, 'create');
        return newId;
      }
      _db.execute('UPDATE users SET name=?,role=? WHERE id=?', [
        name.trim(),
        role,
        id,
      ]);
      _audit('تعديل مستخدم', 'users', id, name.trim());
      _outbox('users', id, 'update');
      return id;
    });
  }

  // ---------- journals ----------
  String _insertJournal({
    required String date,
    required String sourceType,
    required String? sourceId,
    required String memo,
    required List<JournalLineDraft> lines,
    String? reversalOf,
    String costCenter = '',
    String branchName = '',
    String referenceNo = '',
    String journalType = 'daily',
  }) {
    final effective = lines
        .where((l) => l.debitMinor != 0 || l.creditMinor != 0)
        .toList();
    if (effective.isEmpty) return '';
    if (!journalBalanced(effective)) {
      throw StateError('القيد غير متوازن: المدين لا يساوي الدائن');
    }
    final id = newUuid();
    final number = _nextNumber('journal', 'JE');
    _db.execute(
      'INSERT INTO journals(id,number,date,status,source_type,source_id,memo,reversal_of,cost_center,branch_name,reference_no,journal_type,created_at) VALUES(?,?,?,\'posted\',?,?,?,?,?,?,?,?,?)',
      [
        id,
        number,
        date,
        sourceType,
        sourceId,
        memo,
        reversalOf,
        costCenter,
        branchName,
        referenceNo,
        journalType,
        _nowIso(),
      ],
    );
    for (final l in effective) {
      _db.execute(
        'INSERT INTO journal_lines(id,journal_id,account_code,debit_minor,credit_minor,party_id,memo) VALUES(?,?,?,?,?,?,?)',
        [
          newUuid(),
          id,
          l.accountCode,
          l.debitMinor,
          l.creditMinor,
          l.partyId,
          l.memo,
        ],
      );
    }
    return id;
  }

  List<JournalRecord> journals({int limit = 300}) {
    final rs = _db.select(
      '''
SELECT j.*,
 COALESCE((SELECT SUM(debit_minor) FROM journal_lines WHERE journal_id=j.id),0) AS total
FROM journals j ORDER BY j.date DESC, j.created_at DESC LIMIT ?''',
      [limit],
    );
    return rs
        .map(
          (r) => JournalRecord(
            id: r['id'] as String,
            number: r['number'] as String,
            date: r['date'] as String,
            status: r['status'] as String,
            sourceType: r['source_type'] as String,
            sourceId: r['source_id'] as String?,
            memo: r['memo'] as String,
            totalMinor: r['total'] as int,
            costCenter: (r['cost_center'] as String?) ?? '',
            branchName: (r['branch_name'] as String?) ?? '',
            referenceNo: (r['reference_no'] as String?) ?? '',
            journalType: (r['journal_type'] as String?) ?? 'daily',
          ),
        )
        .toList();
  }

  List<JournalLineRecord> journalLines(String journalId) {
    final rs = _db.select(
      '''
SELECT jl.*, COALESCE(a.name_ar,'') AS account_name,
 COALESCE(pt.name,'') AS party_name
FROM journal_lines jl
LEFT JOIN accounts a ON a.code=jl.account_code
LEFT JOIN parties pt ON pt.id=jl.party_id
WHERE jl.journal_id=? ORDER BY jl.debit_minor DESC''',
      [journalId],
    );
    return rs
        .map(
          (r) => JournalLineRecord(
            accountCode: r['account_code'] as String,
            accountName: r['account_name'] as String,
            debitMinor: r['debit_minor'] as int,
            creditMinor: r['credit_minor'] as int,
            partyName: r['party_name'] as String,
            memo: r['memo'] as String,
          ),
        )
        .toList();
  }

  /// Simple manual journal: debit one account, credit another.
  String addManualJournal({
    required String date,
    required String debitAccountCode,
    required String creditAccountCode,
    required int amountMinor,
    String memo = '',
  }) {
    if (amountMinor <= 0) throw ArgumentError('المبلغ يجب أن يكون أكبر من صفر');
    if (debitAccountCode == creditAccountCode) {
      throw ArgumentError('حساب المدين والدائن لا يكونان نفس الحساب');
    }
    return _tx(() {
      final id = _insertJournal(
        date: date,
        sourceType: 'manual',
        sourceId: null,
        memo: memo,
        lines: [
          JournalLineDraft(
            accountCode: debitAccountCode,
            debitMinor: amountMinor,
          ),
          JournalLineDraft(
            accountCode: creditAccountCode,
            creditMinor: amountMinor,
          ),
        ],
      );
      _audit('قيد يدوي', 'journals', id, memo);
      _outbox('journals', id, 'create');
      return id;
    });
  }

  /// Multi-line manual journal («عليكم»/«لكم» rows), balanced check inside.
  String addJournalLines({
    required String date,
    required List<JournalLineDraft> lines,
    String memo = '',
    String costCenter = '',
    String branchName = '',
    String referenceNo = '',
    String journalType = 'daily',
  }) {
    if (lines.length < 2) {
      throw ArgumentError('القيد يحتاج سطرين على الأقل');
    }
    return _tx(() {
      final id = _insertJournal(
        date: date,
        sourceType: 'manual',
        sourceId: null,
        memo: memo,
        lines: lines,
        costCenter: costCenter,
        branchName: branchName,
        referenceNo: referenceNo,
        journalType: journalType,
      );
      if (id.isEmpty) throw ArgumentError('أدخل مبالغ في سطور القيد');
      _audit('قيد يدوي متعدد', 'journals', id, memo);
      _outbox('journals', id, 'create');
      return id;
    });
  }

  void reverseJournal(String journalId) => _tx(() {
    final rs = _db.select('SELECT * FROM journals WHERE id=?', [journalId]);
    if (rs.isEmpty) throw StateError('القيد غير موجود');
    if (rs.first['status'] != 'posted') {
      throw StateError('القيد معكوس مسبقاً ولا يمكن عكسه مرة أخرى');
    }
    if (rs.first['source_type'] == 'document' ||
        rs.first['source_type'] == 'voucher') {
      throw StateError('اعكس المستند أو السند نفسه لينعكس مخزونه أيضاً');
    }
    final lines = _db.select('SELECT * FROM journal_lines WHERE journal_id=?', [
      journalId,
    ]);
    _insertJournal(
      date: todayIso(),
      sourceType: 'reversal',
      sourceId: journalId,
      memo: 'عكس قيد ${rs.first['number']}',
      reversalOf: journalId,
      lines: lines
          .map(
            (r) => JournalLineDraft(
              accountCode: r['account_code'] as String,
              debitMinor: r['credit_minor'] as int,
              creditMinor: r['debit_minor'] as int,
              partyId: r['party_id'] as String?,
            ),
          )
          .toList(),
    );
    _db.execute("UPDATE journals SET status='reversed' WHERE id=?", [
      journalId,
    ]);
    _audit('عكس قيد', 'journals', journalId, '');
    _outbox('journals', journalId, 'reverse');
  });

  // ---------- documents ----------
  List<DocumentRecord> documents({DocKind? kind, int limit = 300}) {
    final rs = _db.select(
      '''
SELECT d.*, COALESCE(pt.name,'') AS party_name
FROM documents d LEFT JOIN parties pt ON pt.id=d.party_id
WHERE (? IS NULL OR d.kind=?)
ORDER BY d.date DESC, d.created_at DESC LIMIT ?''',
      [kind?.code, kind?.code, limit],
    );
    return rs.map(_docFromRow).toList();
  }

  DocumentRecord? documentById(String id) {
    final rs = _db.select(
      '''
SELECT d.*, COALESCE(pt.name,'') AS party_name
FROM documents d LEFT JOIN parties pt ON pt.id=d.party_id
WHERE d.id=?''',
      [id],
    );
    return rs.isEmpty ? null : _docFromRow(rs.first);
  }

  DocumentRecord _docFromRow(Row r) => DocumentRecord(
    id: r['id'] as String,
    kind: DocKindX.fromCode(r['kind'] as String),
    number: r['number'] as String,
    date: r['date'] as String,
    status: r['status'] as String,
    partyId: r['party_id'] as String?,
    partyName: r['party_name'] as String,
    warehouseId: r['warehouse_id'] as String?,
    currencyCode: r['currency_code'] as String,
    rateScaled: r['rate_scaled'] as int,
    onCredit: (r['on_credit'] as int) == 1,
    cashAccountCode: r['cash_account_code'] as String,
    grossMinor: r['gross_minor'] as int,
    discountMinor: r['discount_minor'] as int,
    taxBps: r['tax_bps'] as int,
    taxMinor: r['tax_minor'] as int,
    totalMinor: r['total_minor'] as int,
    totalBaseMinor: r['total_base_minor'] as int,
    notes: r['notes'] as String,
    referenceNo: (r['reference_no'] as String?) ?? '',
    paidMinor: (r['paid_minor'] as int?) ?? 0,
    dueDate: (r['due_date'] as String?) ?? '',
    checkNo: (r['check_no'] as String?) ?? '',
    costCenter: (r['cost_center'] as String?) ?? '',
    branchName: (r['branch_name'] as String?) ?? '',
    truckNo: (r['truck_no'] as String?) ?? '',
    batchNo: (r['batch_no'] as String?) ?? '',
    originalDocumentId: r['original_document_id'] as String?,
    discountBps: (r['discount_bps'] as int?) ?? 0,
    extraChargesMinor: (r['extra_charges_minor'] as int?) ?? 0,
    createdBy: (r['created_by'] as String?) ?? '',
  );

  List<DocumentLineRecord> documentLines(String documentId) {
    final rs = _db.select(
      '''
SELECT dl.*, i.name AS item_name
FROM document_lines dl JOIN items i ON i.id=dl.item_id
WHERE dl.document_id=? ORDER BY dl.rowid''',
      [documentId],
    );
    return rs
        .map(
          (r) => DocumentLineRecord(
            id: r['id'] as String,
            itemId: r['item_id'] as String,
            itemName: r['item_name'] as String,
            qtyMilli: r['qty_milli'] as int,
            unitPriceMinor: r['unit_price_minor'] as int,
            lineTotalMinor: r['line_total_minor'] as int,
            costMinor: r['cost_minor'] as int,
            unitName: (r['unit_name'] as String?) ?? '',
            unitQtyMilli: (r['unit_qty_milli'] as int?) ?? 0,
            unitFactorMilli: (r['unit_factor_milli'] as int?) ?? 1000,
            bonusQtyMilli: (r['bonus_qty_milli'] as int?) ?? 0,
            notes: (r['notes'] as String?) ?? '',
          ),
        )
        .toList();
  }

  void _validateDocumentInput(DocumentInput input) {
    if (input.lines.isEmpty) throw ArgumentError('أضف صنفاً واحداً على الأقل');
    for (final l in input.lines) {
      if (l.qtyMilli <= 0) throw ArgumentError('كمية كل سطر أكبر من صفر');
      if (l.unitPriceMinor < 0) throw ArgumentError('السعر لا يكون سالباً');
    }
    if (input.discountMinor < 0 || input.discountMinor > input.grossMinor) {
      throw ArgumentError('الخصم أكبر من إجمالي الفاتورة');
    }
    if (input.rateScaled <= 0) {
      throw ArgumentError('أدخل سعر صرف صحيحاً لهذه العملة');
    }
    if (input.onCredit && input.partyId == null) {
      throw ArgumentError('اختر العميل/المورد للبيع أو الشراء الآجل');
    }
    final paid = input.paidMinor ?? (input.onCredit ? 0 : input.payableMinor);
    if (paid < 0 || paid > input.payableMinor) {
      throw ArgumentError('المبلغ الواصل أكبر من إجمالي المستند');
    }
    if (paid < input.totalMinor &&
        input.partyId == null &&
        input.kind.affectsStock) {
      throw ArgumentError('اختر الطرف لأن المتبقي سيُقيّد على حسابه');
    }
    if (input.kind.affectsStock && input.warehouseId == null) {
      throw ArgumentError('اختر المخزن');
    }
  }

  /// Saves a draft document (create or update draft). Returns document id.
  String saveDocument(DocumentInput input, {String? id}) {
    _validateDocumentInput(input);
    return _tx(() {
      final totalBase = convertMinor(input.totalMinor, input.rateScaled);
      String docId;
      if (id == null) {
        docId = newUuid();
        final number = _nextNumber('doc_${input.kind.code}', input.kind.prefix);
        _db.execute(
          'INSERT INTO documents(id,kind,number,date,status,party_id,warehouse_id,currency_code,rate_scaled,on_credit,cash_account_code,gross_minor,discount_minor,tax_bps,tax_minor,total_minor,total_base_minor,notes,reference_no,paid_minor,due_date,check_no,cost_center,branch_name,truck_no,batch_no,original_document_id,discount_bps,extra_charges_minor,created_by,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
          [
            docId,
            input.kind.code,
            number,
            input.date,
            'draft',
            input.partyId,
            input.warehouseId,
            input.currencyCode,
            input.rateScaled,
            input.onCredit ? 1 : 0,
            input.cashAccountCode,
            input.grossMinor,
            input.discountMinor,
            input.taxBps,
            input.taxMinor,
            input.totalMinor,
            totalBase,
            input.notes,
            input.referenceNo,
            input.paidMinor ?? (input.onCredit ? 0 : input.payableMinor),
            input.dueDate,
            input.checkNo,
            input.costCenter,
            input.branchName,
            input.truckNo,
            input.batchNo,
            input.originalDocumentId,
            input.discountBps,
            input.extraChargesMinor,
            currentUser,
            _nowIso(),
            _nowIso(),
          ],
        );
      } else {
        final cur = documentById(id);
        if (cur == null) throw StateError('المستند غير موجود');
        if (cur.status != 'draft') {
          throw StateError('لا يمكن تعديل مستند مرحّل؛ اعكسه وأنشئ جديداً');
        }
        final lockDays = int.tryParse(setting('edit_lock_days', '0')) ?? 0;
        if (lockDays > 0) {
          final docDate = DateTime.tryParse(cur.date);
          if (docDate != null &&
              DateTime.now().difference(docDate).inDays > lockDays) {
            throw StateError(
              'منع التعديل: المستند أقدم من $lockDays يوم حسب الإعدادات',
            );
          }
        }
        docId = id;
        _db.execute(
          'UPDATE documents SET date=?,party_id=?,warehouse_id=?,currency_code=?,rate_scaled=?,on_credit=?,cash_account_code=?,gross_minor=?,discount_minor=?,tax_bps=?,tax_minor=?,total_minor=?,total_base_minor=?,notes=?,reference_no=?,paid_minor=?,due_date=?,check_no=?,cost_center=?,branch_name=?,truck_no=?,batch_no=?,original_document_id=?,discount_bps=?,extra_charges_minor=?,updated_at=? WHERE id=?',
          [
            input.date,
            input.partyId,
            input.warehouseId,
            input.currencyCode,
            input.rateScaled,
            input.onCredit ? 1 : 0,
            input.cashAccountCode,
            input.grossMinor,
            input.discountMinor,
            input.taxBps,
            input.taxMinor,
            input.totalMinor,
            totalBase,
            input.notes,
            input.referenceNo,
            input.paidMinor ?? (input.onCredit ? 0 : input.payableMinor),
            input.dueDate,
            input.checkNo,
            input.costCenter,
            input.branchName,
            input.truckNo,
            input.batchNo,
            input.originalDocumentId,
            input.discountBps,
            input.extraChargesMinor,
            _nowIso(),
            docId,
          ],
        );
        _db.execute('DELETE FROM document_lines WHERE document_id=?', [docId]);
      }
      for (final l in input.lines) {
        _db.execute(
          'INSERT INTO document_lines(id,document_id,item_id,qty_milli,unit_price_minor,line_total_minor,unit_name,unit_qty_milli,unit_factor_milli,bonus_qty_milli,notes) VALUES(?,?,?,?,?,?,?,?,?,?,?)',
          [
            newUuid(),
            docId,
            l.itemId,
            l.baseQtyMilli,
            l.unitPriceMinor,
            lineTotalMinor(l.qtyMilli, l.unitPriceMinor),
            l.unitName,
            l.qtyMilli,
            l.unitFactorMilli,
            l.bonusBaseQtyMilli,
            l.notes,
          ],
        );
      }
      _audit(
        id == null ? 'إنشاء مستند' : 'تعديل مسودة',
        'documents',
        docId,
        input.kind.labelAr,
      );
      _outbox('documents', docId, id == null ? 'create' : 'update');
      return docId;
    });
  }

  List<DocumentRecord> searchDocuments({
    String query = '',
    String? status,
    String? fromDate,
    String? toDate,
    String? user,
    int limit = 300,
  }) {
    final where = <String>[];
    final args = <Object?>[];
    if (query.trim().isNotEmpty) {
      where.add(
        "(d.number LIKE ? OR COALESCE(p.name,'') LIKE ? OR d.reference_no LIKE ?)",
      );
      args.addAll(['%$query%', '%$query%', '%$query%']);
    }
    if (status != null && status.isNotEmpty) {
      where.add('d.status=?');
      args.add(status);
    }
    if (fromDate != null && fromDate.isNotEmpty) {
      where.add('d.date>=?');
      args.add(fromDate);
    }
    if (toDate != null && toDate.isNotEmpty) {
      where.add('d.date<=?');
      args.add(toDate);
    }
    if (user != null && user.isNotEmpty) {
      where.add('d.created_by LIKE ?');
      args.add('%$user%');
    }
    final rs = _db.select(
      'SELECT d.*, COALESCE(p.name,\'\') AS party_name '
      'FROM documents d LEFT JOIN parties p ON p.id=d.party_id '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'} '
      'ORDER BY d.date DESC, d.number DESC LIMIT ?',
      [...args, limit],
    );
    return rs.map(_docFromRow).toList();
  }

  String convertQuotationToSale(String quotationId) {
    final doc = documentById(quotationId);
    if (doc == null) throw StateError('عرض السعر غير موجود');
    if (doc.kind != DocKind.quotation) {
      throw StateError('هذا المستند ليس عرض سعر');
    }
    final lines = documentLines(quotationId)
        .map(
          (l) => DocLineInput(
            itemId: l.itemId,
            qtyMilli: l.unitQtyMilli == 0 ? l.qtyMilli : l.unitQtyMilli,
            unitPriceMinor: l.unitPriceMinor,
            unitName: l.unitName,
            unitFactorMilli: l.unitFactorMilli,
            notes: l.notes,
          ),
        )
        .toList();
    return saveDocument(
      DocumentInput(
        kind: DocKind.sale,
        date: todayIso(),
        partyId: doc.partyId,
        warehouseId: doc.warehouseId,
        currencyCode: doc.currencyCode,
        rateScaled: doc.rateScaled,
        onCredit: doc.onCredit,
        cashAccountCode: doc.cashAccountCode,
        discountMinor: doc.discountMinor,
        discountBps: doc.discountBps,
        taxBps: doc.taxBps,
        notes: doc.notes,
        referenceNo: doc.number,
        paidMinor: doc.paidMinor,
        dueDate: doc.dueDate,
        branchName: doc.branchName,
        costCenter: doc.costCenter,
        lines: lines,
      ),
    );
  }

  void deleteDocument(String id) => _tx(() {
    final cur = documentById(id);
    if (cur == null) return;
    if (cur.status != 'draft') {
      throw StateError('لا يمكن حذف مستند مرحّل؛ اعكسه بدلاً من ذلك');
    }
    _db.execute('DELETE FROM documents WHERE id=?', [id]);
    _audit('حذف مسودة', 'documents', id, cur.number);
    _outbox('documents', id, 'delete');
  });

  /// Posts a draft: balanced journal + stock movements atomically.
  void postDocument(String id) => _tx(() {
    final doc = documentById(id);
    if (doc == null) throw StateError('المستند غير موجود');
    if (doc.status == 'posted') {
      throw StateError('المستند مرحّل مسبقاً؛ منع الترحيل المزدوج');
    }
    if (doc.status == 'reversed') {
      throw StateError('المستند معكوس ولا يمكن ترحيله');
    }
    if (!doc.kind.affectsStock) {
      // Quotation / purchase order approval: no journal, no stock.
      _db.execute(
        "UPDATE documents SET status='posted',posted_at=?,updated_at=? WHERE id=?",
        [_nowIso(), _nowIso(), id],
      );
      _audit('اعتماد مستند', 'documents', id, doc.number);
      _outbox('documents', id, 'post');
      return;
    }
    final lines = documentLines(id);
    final warehouseId = doc.warehouseId!;
    // Aggregate quantities per item for the negative-stock check.
    final wanted = <String, int>{};
    for (final l in lines) {
      wanted[l.itemId] = (wanted[l.itemId] ?? 0) + l.qtyMilli + l.bonusQtyMilli;
    }
    if (doc.kind.stockDirection < 0 && !allowNegativeStock) {
      for (final e in wanted.entries) {
        final stock = stockOf(e.key, warehouseId);
        final allowItem = _db.select(
          'SELECT allow_negative FROM items WHERE id=?',
          [e.key],
        );
        final itemAllows =
            allowItem.isNotEmpty &&
            ((allowItem.first['allow_negative'] as int?) ?? 0) == 1;
        if (!itemAllows && stock.qtyMilli < e.value) {
          final name = lines.firstWhere((l) => l.itemId == e.key).itemName;
          throw StateError(
            'المخزون غير كافٍ للصنف «$name»: المتوفر ${formatQtyMilli(stock.qtyMilli)} والمطلوب ${formatQtyMilli(e.value)}',
          );
        }
      }
    }
    var costTotalBase = 0;
    for (final l in lines) {
      final stock = stockOf(l.itemId, warehouseId);
      int lineCostBase;
      int unitCostBase;
      if (doc.kind.stockDirection > 0 && doc.kind == DocKind.purchase) {
        // Net-of-discount line value in base currency is the cost.
        final netShareDoc = doc.grossMinor == 0
            ? l.lineTotalMinor
            : divRound(
                l.lineTotalMinor * (doc.grossMinor - doc.discountMinor),
                doc.grossMinor,
              );
        final chargesShareDoc = doc.grossMinor == 0
            ? 0
            : divRound(
                doc.extraChargesMinor * l.lineTotalMinor,
                doc.grossMinor,
              );
        lineCostBase = convertMinor(
          netShareDoc + chargesShareDoc,
          doc.rateScaled,
        );
        final totalQty = l.qtyMilli + l.bonusQtyMilli;
        unitCostBase = totalQty == 0
            ? 0
            : divRound(lineCostBase * qtyScale, totalQty);
      } else if (doc.kind.stockDirection > 0) {
        // Sale return back in at current average (or price if none).
        unitCostBase = stock.avgCostMinor > 0
            ? stock.avgCostMinor
            : convertMinor(l.unitPriceMinor, doc.rateScaled);
        lineCostBase = lineTotalMinor(
          l.qtyMilli + l.bonusQtyMilli,
          unitCostBase,
        );
      } else {
        unitCostBase = stock.avgCostMinor;
        // Sale below cost guard (per-item flag).
        if (doc.kind == DocKind.sale && unitCostBase > 0) {
          final priceBase = convertMinor(
            l.unitFactorMilli == 0
                ? l.unitPriceMinor
                : divRound(l.unitPriceMinor * 1000, l.unitFactorMilli),
            doc.rateScaled,
          );
          final allowRow = _db.select(
            'SELECT allow_below_cost FROM items WHERE id=?',
            [l.itemId],
          );
          final allowed =
              allowRow.isNotEmpty &&
              ((allowRow.first['allow_below_cost'] as int?) ?? 0) == 1;
          if (!allowed &&
              priceBase < unitCostBase &&
              setting('allow_below_cost') != '1') {
            throw StateError(
              'سعر بيع «${l.itemName}» أقل من التكلفة؛ فعّل السماح في بيانات الصنف أو الإعدادات',
            );
          }
        }
        lineCostBase = lineTotalMinor(
          l.qtyMilli + l.bonusQtyMilli,
          unitCostBase,
        );
      }
      costTotalBase += lineCostBase;
      _db.execute('UPDATE document_lines SET cost_minor=? WHERE id=?', [
        lineCostBase,
        l.id,
      ]);
      _applyStock(
        date: doc.date,
        itemId: l.itemId,
        warehouseId: warehouseId,
        qtyDeltaMilli: doc.kind.stockDirection * (l.qtyMilli + l.bonusQtyMilli),
        unitCostMinor: unitCostBase,
        sourceType: 'document',
        sourceId: id,
      );
    }
    final paidBase = convertMinor(doc.paidMinor, doc.rateScaled);
    final cashOut =
        (doc.kind == DocKind.purchase || doc.kind == DocKind.saleReturn)
        ? paidBase
        : 0;
    if (cashOut > 0 && setting('allow_cash_overdraft') != '1') {
      final bal = accountBalance(doc.cashAccountCode);
      if (bal < cashOut) {
        throw StateError(
          'رصيد الصندوق/البنك غير كافٍ: المتوفر ${formatMinor(bal)} والمطلوب ${formatMinor(cashOut)}. فعّل خيار السماح بالصرف دون رصيد من الإعدادات إن أردت',
        );
      }
    }
    final grossBase = convertMinor(doc.grossMinor, doc.rateScaled);
    final discountBase = convertMinor(doc.discountMinor, doc.rateScaled);
    final taxBase = convertMinor(doc.taxMinor, doc.rateScaled);
    final journalLines = buildDocumentJournal(
      kind: doc.kind,
      grossMinor: grossBase,
      discountMinor: discountBase,
      taxMinor: taxBase,
      costMinor: costTotalBase,
      onCredit: doc.onCredit,
      cashAccountCode: doc.cashAccountCode,
      partyId: doc.partyId,
      paidMinor: paidBase,
      extraChargesMinor: convertMinor(doc.extraChargesMinor, doc.rateScaled),
    );
    final journalId = _insertJournal(
      date: doc.date,
      sourceType: 'document',
      sourceId: id,
      memo: '${doc.kind.labelAr} ${doc.number}',
      lines: journalLines,
    );
    _db.execute(
      "UPDATE documents SET status='posted',journal_id=?,posted_at=?,updated_at=? WHERE id=?",
      [journalId.isEmpty ? null : journalId, _nowIso(), _nowIso(), id],
    );
    if (doc.kind == DocKind.purchase) {
      for (final l in lines) {
        final priceBase = convertMinor(l.unitPriceMinor, doc.rateScaled);
        if (setting('update_purchase_price') == '1') {
          _db.execute('UPDATE items SET purchase_price_minor=? WHERE id=?', [
            priceBase,
            l.itemId,
          ]);
        }
        if (setting('update_sale_price_from_purchase') == '1') {
          // Only refresh when a sale price was typed on the item already
          // is not known here; keep sale price untouched by default data.
        }
      }
    }
    _audit('ترحيل مستند', 'documents', id, '${doc.kind.labelAr} ${doc.number}');
    _outbox('documents', id, 'post');
  });

  /// Reverses a posted document: reversing journal + opposite stock.
  void reverseDocument(String id) => _tx(() {
    final doc = documentById(id);
    if (doc == null) throw StateError('المستند غير موجود');
    if (doc.status != 'posted') {
      throw StateError('لا يمكن عكس مستند غير مرحّل أو معكوس مسبقاً');
    }
    if (doc.kind.affectsStock) {
      final lines = documentLines(id);
      for (final l in lines) {
        final unitCost = l.qtyMilli == 0
            ? 0
            : divRound(l.costMinor * qtyScale, l.qtyMilli);
        _applyStock(
          date: todayIso(),
          itemId: l.itemId,
          warehouseId: doc.warehouseId!,
          qtyDeltaMilli: -doc.kind.stockDirection * l.qtyMilli,
          unitCostMinor: unitCost,
          sourceType: 'document_reversal',
          sourceId: id,
        );
      }
      final rs = _db.select('SELECT journal_id FROM documents WHERE id=?', [
        id,
      ]);
      final journalId = rs.first['journal_id'] as String?;
      if (journalId != null) {
        final jl = _db.select(
          'SELECT * FROM journal_lines WHERE journal_id=?',
          [journalId],
        );
        _insertJournal(
          date: todayIso(),
          sourceType: 'reversal',
          sourceId: id,
          memo: 'عكس ${doc.kind.labelAr} ${doc.number}',
          reversalOf: journalId,
          lines: jl
              .map(
                (r) => JournalLineDraft(
                  accountCode: r['account_code'] as String,
                  debitMinor: r['credit_minor'] as int,
                  creditMinor: r['debit_minor'] as int,
                  partyId: r['party_id'] as String?,
                ),
              )
              .toList(),
        );
        _db.execute("UPDATE journals SET status='reversed' WHERE id=?", [
          journalId,
        ]);
      }
    }
    _db.execute(
      "UPDATE documents SET status='reversed',updated_at=? WHERE id=?",
      [_nowIso(), id],
    );
    _audit('عكس مستند', 'documents', id, doc.number);
    _outbox('documents', id, 'reverse');
  });

  // ---------- vouchers ----------
  List<VoucherRecord> vouchers({String? kind, int limit = 300}) {
    final rs = _db.select(
      '''
SELECT v.*, COALESCE(pt.name,'') AS party_name
FROM vouchers v LEFT JOIN parties pt ON pt.id=v.party_id
WHERE (? IS NULL OR v.kind=?)
ORDER BY v.date DESC, v.created_at DESC LIMIT ?''',
      [kind, kind, limit],
    );
    return rs
        .map(
          (r) => VoucherRecord(
            id: r['id'] as String,
            kind: r['kind'] as String,
            number: r['number'] as String,
            date: r['date'] as String,
            status: r['status'] as String,
            partyId: r['party_id'] as String?,
            partyName: r['party_name'] as String,
            amountMinor: r['amount_minor'] as int,
            currencyCode: r['currency_code'] as String,
            rateScaled: r['rate_scaled'] as int,
            amountBaseMinor: r['amount_base_minor'] as int,
            cashAccountCode: r['cash_account_code'] as String,
            otherAccountCode: r['other_account_code'] as String,
            notes: r['notes'] as String,
            dueDate: (r['due_date'] as String?) ?? '',
            checkNo: (r['check_no'] as String?) ?? '',
            invoiceNo: (r['invoice_no'] as String?) ?? '',
            costCenter: (r['cost_center'] as String?) ?? '',
            branchName: (r['branch_name'] as String?) ?? '',
            payerName: (r['payer_name'] as String?) ?? '',
            referenceNo: (r['reference_no'] as String?) ?? '',
          ),
        )
        .toList();
  }

  /// Creates and posts a receipt/payment voucher immediately.
  String addVoucher({
    required String kind, // receipt payment
    required String date,
    required int amountMinor,
    String currencyCode = 'YER',
    int rateScaled = rateScale,
    String cashAccountCode = Acc.cash,
    required String otherAccountCode,
    String? partyId,
    String notes = '',
    String referenceNo = '',
    String dueDate = '',
    String checkNo = '',
    String invoiceNo = '',
    String costCenter = '',
    String branchName = '',
    String payerName = '',
  }) {
    if (amountMinor <= 0) throw ArgumentError('المبلغ يجب أن يكون أكبر من صفر');
    if (rateScaled <= 0) throw ArgumentError('أدخل سعر صرف صحيحاً');
    return _tx(() {
      final amountBase = convertMinor(amountMinor, rateScaled);
      if (kind == 'payment' && setting('allow_cash_overdraft') != '1') {
        final bal = accountBalance(cashAccountCode);
        if (bal < amountBase) {
          throw StateError(
            'رصيد الصندوق/البنك غير كافٍ: المتوفر ${formatMinor(bal)} والمطلوب ${formatMinor(amountBase)}',
          );
        }
      }
      final id = newUuid();
      final number = _nextNumber(
        'voucher_$kind',
        kind == 'receipt' ? 'RCV' : 'PAY',
      );
      final lines = kind == 'receipt'
          ? buildReceiptJournal(
              amountMinor: amountBase,
              cashAccountCode: cashAccountCode,
              creditAccountCode: otherAccountCode,
              partyId: partyId,
            )
          : buildPaymentJournal(
              amountMinor: amountBase,
              cashAccountCode: cashAccountCode,
              debitAccountCode: otherAccountCode,
              partyId: partyId,
            );
      final journalId = _insertJournal(
        date: date,
        sourceType: 'voucher',
        sourceId: id,
        memo: '${kind == 'receipt' ? 'سند قبض' : 'سند صرف'} $number',
        lines: lines,
      );
      _db.execute(
        'INSERT INTO vouchers(id,kind,number,date,status,party_id,amount_minor,currency_code,rate_scaled,amount_base_minor,cash_account_code,other_account_code,journal_id,notes,reference_no,due_date,check_no,invoice_no,cost_center,branch_name,payer_name,created_by,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        [
          id,
          kind,
          number,
          date,
          'posted',
          partyId,
          amountMinor,
          currencyCode,
          rateScaled,
          amountBase,
          cashAccountCode,
          otherAccountCode,
          journalId,
          notes,
          referenceNo,
          dueDate,
          checkNo,
          invoiceNo,
          costCenter,
          branchName,
          payerName,
          currentUser,
          _nowIso(),
          _nowIso(),
        ],
      );
      _audit(kind == 'receipt' ? 'سند قبض' : 'سند صرف', 'vouchers', id, number);
      _outbox('vouchers', id, 'create');
      return id;
    });
  }

  void reverseVoucher(String id) => _tx(() {
    final rs = _db.select('SELECT * FROM vouchers WHERE id=?', [id]);
    if (rs.isEmpty) throw StateError('السند غير موجود');
    if (rs.first['status'] != 'posted') {
      throw StateError('السند معكوس مسبقاً');
    }
    final journalId = rs.first['journal_id'] as String?;
    if (journalId != null) {
      final jl = _db.select('SELECT * FROM journal_lines WHERE journal_id=?', [
        journalId,
      ]);
      _insertJournal(
        date: todayIso(),
        sourceType: 'reversal',
        sourceId: id,
        memo: 'عكس سند ${rs.first['number']}',
        reversalOf: journalId,
        lines: jl
            .map(
              (r) => JournalLineDraft(
                accountCode: r['account_code'] as String,
                debitMinor: r['credit_minor'] as int,
                creditMinor: r['debit_minor'] as int,
                partyId: r['party_id'] as String?,
              ),
            )
            .toList(),
      );
      _db.execute("UPDATE journals SET status='reversed' WHERE id=?", [
        journalId,
      ]);
    }
    _db.execute(
      "UPDATE vouchers SET status='reversed',updated_at=? WHERE id=?",
      [_nowIso(), id],
    );
    _audit('عكس سند', 'vouchers', id, rs.first['number'] as String);
    _outbox('vouchers', id, 'reverse');
  });

  // ---------- reports ----------
  DashboardData dashboard() {
    final today = todayIso();
    final monthStart = '${today.substring(0, 7)}-01';
    int docSum(List<String> kinds, String from, String to) {
      final marks = kinds.map((_) => '?').join(',');
      final rs = _db.select(
        "SELECT COALESCE(SUM(total_base_minor),0) AS s FROM documents "
        "WHERE status='posted' AND kind IN ($marks) AND date>=? AND date<=?",
        [...kinds, from, to],
      );
      return rs.first['s'] as int;
    }

    final inv = _db.select(
      'SELECT COALESCE(SUM(qty_milli*avg_cost_minor)/1000,0) AS v FROM stock_balances',
    );
    final low = _db.select('''
SELECT COUNT(*) AS c FROM items i
WHERE COALESCE((SELECT SUM(qty_milli) FROM stock_balances WHERE item_id=i.id),0) <= i.min_qty_milli
  AND i.min_qty_milli > 0''');
    final drafts = _db.select(
      "SELECT COUNT(*) AS c FROM documents WHERE status='draft'",
    );
    final partiesCount = _db.select(
      "SELECT COUNT(*) AS c FROM parties WHERE kind IN ('customer','both')",
    );
    final itemsCount = _db.select('SELECT COUNT(*) AS c FROM items');
    return DashboardData(
      todaySalesBaseMinor:
          docSum(['sale'], today, today) -
          docSum(['sale_return'], today, today),
      monthSalesBaseMinor:
          docSum(['sale'], monthStart, today) -
          docSum(['sale_return'], monthStart, today),
      monthPurchasesBaseMinor:
          docSum(['purchase'], monthStart, today) -
          docSum(['purchase_return'], monthStart, today),
      cashBalanceMinor: accountBalance(Acc.cash) + accountBalance(Acc.bank),
      receivablesMinor: accountBalance(Acc.receivables),
      payablesMinor: -accountBalance(Acc.payables),
      inventoryValueMinor: inv.first['v'] as int,
      lowStockCount: low.first['c'] as int,
      draftCount: drafts.first['c'] as int,
      customersCount: partiesCount.first['c'] as int,
      itemsCount: itemsCount.first['c'] as int,
    );
  }

  List<ReportRow> trialBalance({required String from, required String to}) {
    final rs = _db.select(
      '''
SELECT a.code, a.name_ar,
 COALESCE(SUM(CASE WHEN j.date<? THEN jl.debit_minor-jl.credit_minor ELSE 0 END),0) AS opening,
 COALESCE(SUM(CASE WHEN j.date>=? AND j.date<=? THEN jl.debit_minor ELSE 0 END),0) AS debit,
 COALESCE(SUM(CASE WHEN j.date>=? AND j.date<=? THEN jl.credit_minor ELSE 0 END),0) AS credit
FROM accounts a
LEFT JOIN journal_lines jl ON jl.account_code=a.code
LEFT JOIN journals j ON j.id=jl.journal_id AND j.status IN ('posted','reversed')
WHERE a.is_group=0
GROUP BY a.code, a.name_ar
HAVING opening<>0 OR debit<>0 OR credit<>0
ORDER BY a.code''',
      [from, from, to, from, to],
    );
    return rs
        .map(
          (r) => ReportRow(
            label: '${r['code']} ${r['name_ar']}',
            debitMinor: r['debit'] as int,
            creditMinor: r['credit'] as int,
            balanceMinor:
                (r['opening'] as int) +
                (r['debit'] as int) -
                (r['credit'] as int),
          ),
        )
        .toList();
  }

  ({List<ReportRow> revenue, List<ReportRow> expense, int netMinor})
  incomeStatement({required String from, required String to}) {
    List<ReportRow> rowsFor(String type, bool creditNormal) {
      final rs = _db.select(
        '''
SELECT a.code, a.name_ar,
 COALESCE(SUM(jl.debit_minor),0) AS debit,
 COALESCE(SUM(jl.credit_minor),0) AS credit
FROM accounts a
LEFT JOIN journal_lines jl ON jl.account_code=a.code
LEFT JOIN journals j ON j.id=jl.journal_id AND j.status IN ('posted','reversed')
  AND j.date>=? AND j.date<=?
WHERE a.type=? AND a.is_group=0
GROUP BY a.code, a.name_ar
HAVING debit<>0 OR credit<>0
ORDER BY a.code''',
        [from, to, type],
      );
      return rs
          .map(
            (r) => ReportRow(
              label: '${r['code']} ${r['name_ar']}',
              debitMinor: r['debit'] as int,
              creditMinor: r['credit'] as int,
              balanceMinor: creditNormal
                  ? (r['credit'] as int) - (r['debit'] as int)
                  : (r['debit'] as int) - (r['credit'] as int),
            ),
          )
          .toList();
    }

    final revenue = rowsFor('revenue', true);
    final expense = rowsFor('expense', false);
    final net =
        revenue.fold<int>(0, (s, r) => s + r.balanceMinor) -
        expense.fold<int>(0, (s, r) => s + r.balanceMinor);
    return (revenue: revenue, expense: expense, netMinor: net);
  }

  ({
    List<ReportRow> assets,
    List<ReportRow> liabilities,
    List<ReportRow> equity,
    int retainedMinor,
  })
  balanceSheet({required String asOf}) {
    List<ReportRow> rowsFor(String type, bool creditNormal) {
      final rs = _db.select(
        '''
SELECT a.code, a.name_ar,
 COALESCE(SUM(jl.debit_minor-jl.credit_minor),0) AS balance
FROM accounts a
LEFT JOIN journal_lines jl ON jl.account_code=a.code
LEFT JOIN journals j ON j.id=jl.journal_id AND j.status IN ('posted','reversed') AND j.date<=?
WHERE a.type=? AND a.is_group=0
GROUP BY a.code, a.name_ar
HAVING balance<>0
ORDER BY a.code''',
        [asOf, type],
      );
      return rs
          .map(
            (r) => ReportRow(
              label: '${r['code']} ${r['name_ar']}',
              balanceMinor: creditNormal
                  ? -(r['balance'] as int)
                  : r['balance'] as int,
            ),
          )
          .toList();
    }

    final inc = incomeStatement(from: '0000-01-01', to: asOf);
    return (
      assets: rowsFor('asset', false),
      liabilities: rowsFor('liability', true),
      equity: rowsFor('equity', true),
      retainedMinor: inc.netMinor,
    );
  }

  List<ReportRow> accountStatement({
    required String accountCode,
    required String from,
    required String to,
  }) {
    final openingRs = _db.select(
      '''
SELECT COALESCE(SUM(jl.debit_minor-jl.credit_minor),0) AS b
FROM journal_lines jl JOIN journals j ON j.id=jl.journal_id
WHERE jl.account_code=? AND j.status IN ('posted','reversed') AND j.date<?''',
      [accountCode, from],
    );
    var running = openingRs.first['b'] as int;
    final rows = <ReportRow>[
      ReportRow(label: 'رصيد افتتاحي', balanceMinor: running, date: from),
    ];
    final rs = _db.select(
      '''
SELECT j.date, j.number, j.memo, jl.debit_minor, jl.credit_minor,
 COALESCE(pt.name,'') AS party_name
FROM journal_lines jl
JOIN journals j ON j.id=jl.journal_id
LEFT JOIN parties pt ON pt.id=jl.party_id
WHERE jl.account_code=? AND j.status IN ('posted','reversed') AND j.date>=? AND j.date<=?
ORDER BY j.date, j.created_at''',
      [accountCode, from, to],
    );
    for (final r in rs) {
      running += (r['debit_minor'] as int) - (r['credit_minor'] as int);
      rows.add(
        ReportRow(
          label: '${r['number']} ${r['memo']}',
          subLabel: r['party_name'] as String,
          date: r['date'] as String,
          debitMinor: r['debit_minor'] as int,
          creditMinor: r['credit_minor'] as int,
          balanceMinor: running,
        ),
      );
    }
    return rows;
  }

  List<ReportRow> partyStatement({
    required String partyId,
    required String from,
    required String to,
  }) {
    final rs = _db.select(
      '''
SELECT j.date, j.number, j.memo, jl.debit_minor, jl.credit_minor, jl.account_code
FROM journal_lines jl JOIN journals j ON j.id=jl.journal_id
WHERE jl.party_id=? AND j.status IN ('posted','reversed') AND j.date>=? AND j.date<=?
ORDER BY j.date, j.created_at''',
      [partyId, from, to],
    );
    var running = 0;
    final rows = <ReportRow>[];
    for (final r in rs) {
      running += (r['debit_minor'] as int) - (r['credit_minor'] as int);
      rows.add(
        ReportRow(
          label: '${r['number']} ${r['memo']}',
          subLabel: r['account_code'] as String,
          date: r['date'] as String,
          debitMinor: r['debit_minor'] as int,
          creditMinor: r['credit_minor'] as int,
          balanceMinor: running,
        ),
      );
    }
    return rows;
  }

  List<ReportRow> salesPurchaseSummary({
    required String from,
    required String to,
  }) {
    final rs = _db.select(
      '''
SELECT kind, COUNT(*) AS c, COALESCE(SUM(total_base_minor),0) AS total,
 COALESCE(SUM(gross_minor),0) AS gross
FROM documents
WHERE status='posted' AND date>=? AND date<=?
GROUP BY kind ORDER BY kind''',
      [from, to],
    );
    return rs
        .map(
          (r) => ReportRow(
            label: DocKindX.fromCode(r['kind'] as String).labelAr,
            count: r['c'] as int,
            balanceMinor: r['total'] as int,
          ),
        )
        .toList();
  }

  List<ReportRow> inventoryValuation() {
    final rs = _db.select('''
SELECT i.name, i.min_qty_milli, w.name AS warehouse_name,
 sb.qty_milli, sb.avg_cost_minor
FROM stock_balances sb
JOIN items i ON i.id=sb.item_id
JOIN warehouses w ON w.id=sb.warehouse_id
WHERE sb.qty_milli<>0
ORDER BY i.name, w.name''');
    return rs
        .map(
          (r) => ReportRow(
            label: r['name'] as String,
            subLabel:
                '${r['warehouse_name']} • متوسط تكلفة ${formatMinor(r['avg_cost_minor'] as int)}'
                '${(r['qty_milli'] as int) <= (r['min_qty_milli'] as int) && (r['min_qty_milli'] as int) > 0 ? ' • تنبيه حد أدنى' : ''}',
            qtyMilli: r['qty_milli'] as int,
            balanceMinor: lineTotalMinor(
              r['qty_milli'] as int,
              r['avg_cost_minor'] as int,
            ),
          ),
        )
        .toList();
  }

  List<ReportRow> lowStock() {
    return items(limit: 1000)
        .where((i) => i.minQtyMilli > 0 && i.qtyMilli <= i.minQtyMilli)
        .map(
          (i) => ReportRow(
            label: i.name,
            subLabel:
                'الحد الأدنى ${formatQtyMilli(i.minQtyMilli)} ${i.unitName}',
            qtyMilli: i.qtyMilli,
          ),
        )
        .toList();
  }

  // ---------- shifts / jobs / branches / employees ----------
  List<ShiftInfo> shifts() {
    final rs = _db.select('SELECT * FROM shifts ORDER BY from_time');
    return rs
        .map(
          (r) => ShiftInfo(
            id: r['id'] as String,
            name: r['name'] as String,
            fromTime: r['from_time'] as String,
            toTime: r['to_time'] as String,
            overtime: (r['overtime'] as int) == 1,
            isActive: (r['is_active'] as int) == 1,
          ),
        )
        .toList();
  }

  String saveShift({
    String? id,
    required String name,
    String fromTime = '',
    String toTime = '',
    bool overtime = false,
    bool isActive = true,
  }) {
    if (name.trim().isEmpty) throw ArgumentError('اسم الوردية مطلوب');
    return _tx(() {
      if (id == null) {
        final newId = newUuid();
        _db.execute(
          'INSERT INTO shifts(id,name,from_time,to_time,overtime,is_active) VALUES(?,?,?,?,?,?)',
          [
            newId,
            name.trim(),
            fromTime,
            toTime,
            overtime ? 1 : 0,
            isActive ? 1 : 0,
          ],
        );
        _audit('إضافة وردية', 'shifts', newId, name.trim());
        _outbox('shifts', newId, 'create');
        return newId;
      }
      _db.execute(
        'UPDATE shifts SET name=?,from_time=?,to_time=?,overtime=?,is_active=? WHERE id=?',
        [name.trim(), fromTime, toTime, overtime ? 1 : 0, isActive ? 1 : 0, id],
      );
      _audit('تعديل وردية', 'shifts', id, name.trim());
      _outbox('shifts', id, 'update');
      return id;
    });
  }

  List<JobType> jobTypes() {
    final rs = _db.select('SELECT * FROM job_types ORDER BY name');
    return rs
        .map((r) => JobType(id: r['id'] as String, name: r['name'] as String))
        .toList();
  }

  String saveJobType(String name) {
    if (name.trim().isEmpty) throw ArgumentError('اسم الوظيفة مطلوب');
    return _tx(() {
      final ex = _db.select('SELECT id FROM job_types WHERE name=?', [
        name.trim(),
      ]);
      if (ex.isNotEmpty) return ex.first['id'] as String;
      final id = newUuid();
      _db.execute('INSERT INTO job_types(id,name) VALUES(?,?)', [
        id,
        name.trim(),
      ]);
      _audit('إضافة وظيفة', 'job_types', id, name.trim());
      _outbox('job_types', id, 'create');
      return id;
    });
  }

  List<BranchInfo> branches() {
    final rs = _db.select('SELECT * FROM branches ORDER BY name');
    return rs
        .map(
          (r) => BranchInfo(id: r['id'] as String, name: r['name'] as String),
        )
        .toList();
  }

  String saveBranch(String name) {
    if (name.trim().isEmpty) throw ArgumentError('اسم الفرع مطلوب');
    return _tx(() {
      final ex = _db.select('SELECT id FROM branches WHERE name=?', [
        name.trim(),
      ]);
      if (ex.isNotEmpty) return ex.first['id'] as String;
      final id = newUuid();
      _db.execute('INSERT INTO branches(id,name) VALUES(?,?)', [
        id,
        name.trim(),
      ]);
      _audit('إضافة فرع', 'branches', id, name.trim());
      _outbox('branches', id, 'create');
      return id;
    });
  }

  List<EmployeeInfo> employees() {
    final rs = _db.select('''
SELECT e.*, COALESCE(j.name,'') AS job_name, COALESCE(b.name,'') AS branch_name
FROM employees e
LEFT JOIN job_types j ON j.id=e.job_id
LEFT JOIN branches b ON b.id=e.branch_id
ORDER BY e.name''');
    return rs
        .map(
          (r) => EmployeeInfo(
            id: r['id'] as String,
            name: r['name'] as String,
            jobName: r['job_name'] as String,
            branchName: r['branch_name'] as String,
            salaryAccountCode: r['salary_account_code'] as String,
          ),
        )
        .toList();
  }

  String saveEmployee({
    required String name,
    String? jobId,
    String? branchId,
    String salaryAccountCode = Acc.operatingExpense,
  }) {
    if (name.trim().isEmpty) throw ArgumentError('اسم الموظف مطلوب');
    return _tx(() {
      final id = newUuid();
      _db.execute(
        'INSERT INTO employees(id,name,job_id,branch_id,salary_account_code,created_at) VALUES(?,?,?,?,?,?)',
        [id, name.trim(), jobId, branchId, salaryAccountCode, _nowIso()],
      );
      _audit('إضافة موظف', 'employees', id, name.trim());
      _outbox('employees', id, 'create');
      return id;
    });
  }

  /// Last posted unit price (document currency minor) of an item,
  /// optionally for a specific party. Null when never traded.
  int? lastPrice({
    required String itemId,
    required DocKind kind,
    String? partyId,
  }) {
    final rs = _db.select(
      '''
SELECT dl.unit_price_minor FROM document_lines dl
JOIN documents d ON d.id=dl.document_id
WHERE dl.item_id=? AND d.kind=? AND d.status='posted'
  AND (? IS NULL OR d.party_id=?)
ORDER BY d.date DESC, d.created_at DESC LIMIT 1''',
      [itemId, kind.code, partyId, partyId],
    );
    return rs.isEmpty ? null : rs.first['unit_price_minor'] as int;
  }

  // ---------- backup ----------
  String exportBackup() {
    Directory(backupDir).createSync(recursive: true);
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');
    final target = p.join(backupDir, 'alwafi-backup-$stamp.db');
    final escaped = target.replaceAll("'", "''");
    _db.execute("VACUUM INTO '$escaped'");
    _tx(() => _audit('نسخ احتياطي', 'backup', null, target));
    return target;
  }

  List<String> listBackups() {
    final dir = Directory(backupDir);
    if (!dir.existsSync()) return const [];
    final files =
        dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.db'))
            .map((f) => f.path)
            .toList()
          ..sort((a, b) => b.compareTo(a));
    return files;
  }

  /// Validates [sourcePath] then replaces the live database with it.
  /// A safety backup of the current database is taken first.
  void importBackup(String sourcePath) {
    final src = File(sourcePath);
    if (!src.existsSync()) throw StateError('ملف النسخة غير موجود');
    Database? probe;
    try {
      probe = sqlite3.open(sourcePath, mode: OpenMode.readOnly);
      final integrity = probe.select('PRAGMA integrity_check');
      final ok =
          integrity.isNotEmpty &&
          (integrity.first.values.first?.toString() == 'ok');
      if (!ok) throw StateError('فحص سلامة النسخة فشل');
      final tables = probe.select(
        "SELECT COUNT(*) AS c FROM sqlite_master WHERE type='table' AND name IN ('documents','journals','items','settings')",
      );
      if ((tables.first['c'] as int) < 4) {
        throw StateError('الملف ليس نسخة قاعدة الوافي');
      }
      final ver = probe.select(
        "SELECT value FROM settings WHERE key='schema_version'",
      );
      if (ver.isEmpty) throw StateError('الملف ليس نسخة قاعدة الوافي');
    } finally {
      probe?.close();
    }
    exportBackup(); // safety copy of current data
    _db.close();
    for (final suffix in ['', '-wal', '-shm']) {
      final f = File('$dbPath$suffix');
      if (f.existsSync()) f.deleteSync();
    }
    src.copySync(dbPath);
    _open();
    _migrateAndSeed();
    _tx(() => _audit('استعادة نسخة', 'backup', null, sourcePath));
  }
}
