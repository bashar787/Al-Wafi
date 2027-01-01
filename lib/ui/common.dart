import 'package:flutter/material.dart';

import '../core/accounting.dart';

String money(int minor, [String currency = '']) =>
    currency.isEmpty ? formatMinor(minor) : '${formatMinor(minor)} $currency';

void showError(BuildContext context, Object error) {
  final msg = error is StateError
      ? error.message
      : error is ArgumentError
      ? '${error.message}'
      : '$error';
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(msg), backgroundColor: Colors.red.shade700),
  );
}

void showOk(BuildContext context, String msg) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

Future<bool> confirmDialog(
  BuildContext context,
  String title,
  String body,
) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('تأكيد'),
        ),
      ],
    ),
  );
  return r ?? false;
}

InputDecoration fieldDeco(String label, {String? hint, IconData? icon}) {
  return InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: icon == null ? null : Icon(icon),
    border: const OutlineInputBorder(),
    isDense: true,
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.message, {super.key, this.icon = Icons.inbox_outlined});
  final String message;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

String todayLabel() {
  final n = DateTime.now();
  return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

Future<String?> pickDate(BuildContext context, String initial) async {
  final parsed = DateTime.tryParse(initial) ?? DateTime.now();
  final picked = await showDatePicker(
    context: context,
    initialDate: parsed,
    firstDate: DateTime(2000),
    lastDate: DateTime(2100),
    locale: const Locale('ar'),
  );
  if (picked == null) return null;
  return '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
}

class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final v = await pickDate(context, value);
        if (v != null) onChanged(v);
      },
      child: InputDecorator(
        decoration: fieldDeco(label, icon: Icons.calendar_month_outlined),
        child: Text(value),
      ),
    );
  }
}

/// Search field that reports every keystroke (search any word).
class SearchField extends StatelessWidget {
  const SearchField({super.key, required this.hint, required this.onChanged});
  final String hint;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: TextField(
        onChanged: onChanged,
        decoration: fieldDeco(hint, icon: Icons.search),
      ),
    );
  }
}

Widget statusChip(String status, String label) {
  final color = switch (status) {
    'posted' => Colors.green,
    'reversed' => Colors.red,
    _ => Colors.orange,
  };
  return Chip(
    label: Text(label, style: const TextStyle(fontSize: 12)),
    side: BorderSide(color: color),
    visualDensity: VisualDensity.compact,
  );
}
