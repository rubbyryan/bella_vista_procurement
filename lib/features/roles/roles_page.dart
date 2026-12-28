import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/role_guide.dart';
import '../../core/shell.dart' show navFor;
import '../../core/state.dart';
import '../../core/theme/bv_theme.dart';
import '../../core/widgets.dart';

/// Read-only description of every role: its job, what it can and cannot do, and its menus
/// (correction 3). Roles are fixed; to give someone different rights, change their role on Users.
class RolesPage extends ConsumerStatefulWidget {
  const RolesPage({super.key});
  @override
  ConsumerState<RolesPage> createState() => _RolesPageState();
}

class _RolesPageState extends ConsumerState<RolesPage> {
  String _q = '';

  bool _matches(RoleGuide g) {
    final q = _q.trim().toLowerCase();
    if (q.isEmpty) return true;
    return g.title.toLowerCase().contains(q) ||
        g.accountRoles.any((r) => r.label.toLowerCase().contains(q)) ||
        g.can.any((c) => c.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final mine = guideForCode(ref.watch(sessionProvider)?.roleCode ?? '');
    final list = kRoleGuides.where(_matches).toList();
    return PageBody(
      title: 'Roles',
      subtitle: 'What each role is for and what it can and cannot do. Read-only: set a person\'s role on Users.',
      children: [
        const _SignersPanel(),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('For everyone', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            for (final r in kRulesForEveryone) _Line(Icons.info_outline_rounded, r, Theme.of(context).colorScheme.primary),
          ]),
        ),
        SizedBox(
          width: 320,
          child: TextField(
            onChanged: (v) => setState(() => _q = v),
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'Find a role, e.g. Chef or vouchers',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
        ),
        if (list.isEmpty) const Panel(child: Text('No role matches.')),
        for (final g in list) RoleCard(g, highlight: g == mine),
      ],
    );
  }
}

/// One role: job, can, cannot, accounts and menus. Also used in Settings for "Your role".
class RoleCard extends StatelessWidget {
  const RoleCard(this.g, {super.key, this.highlight = false, this.showAccounts = true});
  final RoleGuide g;
  final bool highlight;
  final bool showAccounts;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final menus = navFor(g.appRole, g.code ?? '').map((n) => n.label).where((l) => l != 'Settings').toSet().toList();
    final accounts = g.accountRoles.map((r) => r.label).toList();
    return Panel(
      title: g.title,
      trailing: highlight ? const StatusChip('Your role', StatusKind.success) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(g.job, style: t.textTheme.bodyLarge),
        const SizedBox(height: 12),
        LayoutBuilder(builder: (context, c) {
          final can = _List('Can', Icons.check_circle_rounded, BVColors.success, g.can);
          final cannot = _List('Cannot', Icons.block_rounded, t.colorScheme.error, g.cannot);
          if (c.maxWidth < 700) {
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [can, const SizedBox(height: 12), cannot]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 3, child: can),
            const SizedBox(width: 24),
            Expanded(flex: 2, child: cannot),
          ]);
        }),
        const SizedBox(height: 12),
        Text('Menus', style: t.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final m in menus) Chip(label: Text(m), visualDensity: VisualDensity.compact),
        ]),
        if (showAccounts) ...[
          const SizedBox(height: 12),
          Text('Account roles with these rights', style: t.textTheme.labelLarge),
          const SizedBox(height: 4),
          Text(accounts.join(', ')),
        ],
      ]),
    );
  }
}

class _List extends StatelessWidget {
  const _List(this.title, this.icon, this.color, this.items);
  final String title;
  final IconData icon;
  final Color color;
  final List<String> items;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: color)),
        const SizedBox(height: 6),
        for (final i in items) _Line(icon, i, color),
      ]);
}

class _Line extends StatelessWidget {
  const _Line(this.icon, this.text, this.color);
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 2), child: Icon(icon, size: 16, color: color)),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ]),
      );
}

/// Who signs at each amount (BVC-BOP-PROC-003 s.3.3 and s.3.4).
class _SignersPanel extends StatelessWidget {
  const _SignersPanel();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    TableRow row(List<String> c, {bool head = false}) => TableRow(
          decoration: head ? BoxDecoration(color: t.colorScheme.primary.withValues(alpha: 0.08)) : null,
          children: [
            for (final s in c)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Text(s, style: head ? t.textTheme.labelLarge : null),
              ),
          ],
        );
    return Panel(
      title: 'Who signs what',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Table(
          columnWidths: const {0: FlexColumnWidth(2), 1: FlexColumnWidth(4), 2: FlexColumnWidth(3)},
          border: TableBorder(horizontalInside: BorderSide(color: t.dividerColor)),
          children: [
            row(['Amount', 'Purchase request (in order)', 'Payment voucher'], head: true),
            row(['Up to USD 300', 'Headmaster, OM', 'OM']),
            row(['Above USD 300', 'Headmaster, OM, then OD1 and OD2', 'OM, then OD1 and OD2']),
            row(['Above USD 1,000 or outside budget', 'Headmaster, OM, OD1 and OD2, then RA', 'OM, OD1 and OD2, then RA']),
          ],
        ),
        const SizedBox(height: 8),
        const Text('Three quotations from different suppliers from USD 500 (PROC-003 s.3.4). '
            'Requisitions: Headmaster, then OM, whatever the amount.'),
      ]),
    );
  }
}
