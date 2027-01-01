import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'core/accounting.dart';
import 'data/db.dart';
import 'ui/admin.dart';
import 'ui/common.dart';
import 'ui/documents.dart';
import 'ui/master.dart';
import 'ui/reports.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final docs = await getApplicationDocumentsDirectory();
  final db = AlWafiDb.openAt(
    p.join(docs.path, 'alwafi.db'),
    p.join(docs.path, 'backups'),
  );
  runApp(AlWafiApp(db: db));
}

class AlWafiApp extends StatelessWidget {
  const AlWafiApp({super.key, required this.db});
  final AlWafiDb db;

  @override
  Widget build(BuildContext context) {
    final fontScale =
        (int.tryParse(db.setting('font_scale_percent', '100')) ?? 100) / 100;
    return MaterialApp(
      title: 'الوافي',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0B5FA5),
          brightness: Brightness.light,
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0B5FA5),
          brightness: Brightness.dark,
        ),
      ),
      themeMode: ThemeMode.system,
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(
            textScaler: TextScaler.linear(
              mq.textScaler.scale(1) * fontScale.clamp(0.8, 1.6),
            ),
          ),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      home: HomeShell(db: db),
    );
  }
}

class _Section {
  const _Section(this.label, this.icon);
  final String label;
  final IconData icon;
}

const _sections = <_Section>[
  _Section('لوحة المؤشرات', Icons.dashboard_outlined),
  _Section('الحسابات', Icons.account_balance_outlined),
  _Section('المبيعات', Icons.point_of_sale_outlined),
  _Section('المشتريات', Icons.shopping_cart_outlined),
  _Section('المخزون', Icons.inventory_2_outlined),
  _Section('التقارير', Icons.assessment_outlined),
  _Section('الأمان والرقابة', Icons.shield_outlined),
  _Section('إدارة النظام', Icons.settings_outlined),
];

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.db});
  final AlWafiDb db;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  int _generation = 0; // bump to refresh screens after returning

  Widget _screen(int i) {
    final db = widget.db;
    return switch (i) {
      0 => DashboardScreen(
        key: ValueKey('dash-$_generation'),
        db: db,
        onNavigate: (j) => setState(() => _index = j),
      ),
      1 => AccountsScreen(key: ValueKey('acc-$_generation'), db: db),
      2 => DocumentsScreen(
        key: ValueKey('sales-$_generation'),
        db: db,
        kinds: const [DocKind.sale, DocKind.saleReturn, DocKind.quotation],
        title: 'المبيعات',
      ),
      3 => DocumentsScreen(
        key: ValueKey('pur-$_generation'),
        db: db,
        kinds: const [
          DocKind.purchase,
          DocKind.purchaseReturn,
          DocKind.purchaseOrder,
        ],
        title: 'المشتريات',
      ),
      4 => InventoryScreen(key: ValueKey('inv-$_generation'), db: db),
      5 => ReportsScreen(key: ValueKey('rep-$_generation'), db: db),
      6 => SecurityScreen(key: ValueKey('sec-$_generation'), db: db),
      _ => AdminScreen(key: ValueKey('adm-$_generation'), db: db),
    };
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final company = widget.db.setting('company_name');
    final title = company.isEmpty ? 'الوافي' : 'الوافي — $company';
    if (wide) {
      // Computer-like layout: section rail + content, nothing removed.
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _index,
              onDestinationSelected: (i) => setState(() {
                _index = i;
                _generation++;
              }),
              labelType: NavigationRailLabelType.all,
              destinations: [
                for (final s in _sections)
                  NavigationRailDestination(
                    icon: Icon(s.icon),
                    label: Text(s.label),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: _screen(_index)),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: _screen(_index),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() {
          _index = i;
          _generation++;
        }),
        destinations: [
          for (final s in _sections)
            NavigationDestination(icon: Icon(s.icon), label: s.label),
        ],
      ),
    );
  }
}

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.db,
    required this.onNavigate,
  });
  final AlWafiDb db;
  final ValueChanged<int> onNavigate;

  @override
  Widget build(BuildContext context) {
    final d = db.dashboard();
    final base = db.setting('base_currency', 'YER');
    final cards = <(String, String, IconData, int)>[
      (
        'مبيعات اليوم',
        money(d.todaySalesBaseMinor, base),
        Icons.today_outlined,
        2,
      ),
      (
        'مبيعات الشهر',
        money(d.monthSalesBaseMinor, base),
        Icons.calendar_month_outlined,
        2,
      ),
      (
        'مشتريات الشهر',
        money(d.monthPurchasesBaseMinor, base),
        Icons.shopping_cart_outlined,
        3,
      ),
      (
        'الصندوق والبنك',
        money(d.cashBalanceMinor, base),
        Icons.account_balance_wallet_outlined,
        1,
      ),
      ('ذمم العملاء', money(d.receivablesMinor, base), Icons.people_outline, 1),
      (
        'ذمم الموردين',
        money(d.payablesMinor, base),
        Icons.local_shipping_outlined,
        1,
      ),
      (
        'قيمة المخزون',
        money(d.inventoryValueMinor, base),
        Icons.inventory_2_outlined,
        4,
      ),
      (
        'تنبيه حد أدنى',
        '${d.lowStockCount} صنف',
        Icons.warning_amber_outlined,
        4,
      ),
      ('مسودات بانتظار الترحيل', '${d.draftCount}', Icons.drafts_outlined, 2),
      (
        'عملاء / أصناف',
        '${d.customersCount} / ${d.itemsCount}',
        Icons.category_outlined,
        4,
      ),
    ];
    return ListView(
      children: [
        const SectionTitle('لوحة المؤشرات'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'كل الأرقام من عملياتك الفعلية المرحّلة. ابدأ بإضافة صنف وعميل ثم فاتورة.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 240,
            mainAxisExtent: 118,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
          ),
          itemCount: cards.length,
          itemBuilder: (context, i) {
            final c = cards[i];
            return Card(
              child: InkWell(
                onTap: () => onNavigate(c.$4),
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(c.$3, color: Theme.of(context).colorScheme.primary),
                      const Spacer(),
                      Text(
                        c.$2,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(c.$1, style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        const SectionTitle('إجراءات سريعة'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => onNavigate(2),
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('فاتورة مبيعات'),
              ),
              FilledButton.tonalIcon(
                onPressed: () => onNavigate(3),
                icon: const Icon(Icons.shopping_bag_outlined),
                label: const Text('فاتورة مشتريات'),
              ),
              FilledButton.tonalIcon(
                onPressed: () => onNavigate(4),
                icon: const Icon(Icons.add_box_outlined),
                label: const Text('الأصناف والمخزون'),
              ),
              FilledButton.tonalIcon(
                onPressed: () => onNavigate(5),
                icon: const Icon(Icons.assessment_outlined),
                label: const Text('التقارير'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        if (Platform.isAndroid || Platform.isWindows)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text('الوافي v0.1.0 — يعمل دون إنترنت، وبياناتك على جهازك.'),
          ),
      ],
    );
  }
}
