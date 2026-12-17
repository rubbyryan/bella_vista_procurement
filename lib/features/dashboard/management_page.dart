import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../core/state.dart';
import '../../core/widgets.dart';

/// Management summary for the Super Admin, Head of Accounts and Operations Manager (correction 22):
/// what moved in the period, what is waiting now, and where the BOPs were not followed.
class ManagementPage extends ConsumerStatefulWidget {
  const ManagementPage({super.key});
  @override
  ConsumerState<ManagementPage> createState() => _ManagementPageState();
}

class _ManagementPageState extends ConsumerState<ManagementPage> {
  String _period = 'This month';
  DateTimeRange? _custom;
  String? _kind; // exception filter

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  (DateTime, DateTime) _range() {
    final today = _day(DateTime.now());
    return switch (_period) {
      'Last 30 days' => (today.subtract(const Duration(days: 29)), today),
      'Last month' => (DateTime(today.year, today.month - 1, 1), DateTime(today.year, today.month, 0)),
      'This year' => (DateTime(today.year, 1, 1), today),
      'Custom' when _custom != null => (_day(_custom!.start), _day(_custom!.end)),
      _ => (DateTime(today.year, today.month, 1), today),
    };
  }

  Future<void> _pickCustom() async {
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
      initialDateRange: _custom,
    );
    if (r != null) {
      setState(() {
        _custom = r;
        _period = 'Custom';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final key = _range();
    final data = ref.watch(managementP(key));
    return PageBody(
      title: 'Management summary',
      subtitle: '${dmy(key.$1)} to ${dmy(key.$2)}. Figures for the period; "now" figures are as of today.',
      actions: [
        RefreshAction(watching: [managementP(key)], label: 'Refresh', onPressed: () => ref.invalidate(managementP(key))),
      ],
      children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in const ['This month', 'Last 30 days', 'Last month', 'This year'])
            ChoiceChip(label: Text(p), selected: _period == p, onSelected: (_) => setState(() => _period = p)),
          ChoiceChip(
            label: Text(_period == 'Custom' && _custom != null ? '${dm(_custom!.start)} - ${dm(_custom!.end)}' : 'Choose dates'),
            selected: _period == 'Custom',
            onSelected: (_) => _pickCustom(),
          ),
        ]),
        AsyncBody<ManagementSummary>(
          value: data,
          onRetry: () => ref.invalidate(managementP(key)),
          builder: (m) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _compliance(context, m),
            const SizedBox(height: 16),
            _section('Requisitions', [
              KpiCard(label: 'Raised', value: '${m.n('requisitions', 'raised')}', icon: Icons.description_rounded),
              KpiCard(label: 'Resolved (issued)', value: '${m.n('requisitions', 'resolved')}', icon: Icons.task_alt_rounded),
              KpiCard(label: 'Sent to purchasing', value: '${m.n('requisitions', 'convertedToPurchase')}', icon: Icons.shopping_cart_rounded),
              KpiCard(label: 'Rejected', value: '${m.n('requisitions', 'rejected')}', icon: Icons.block_rounded),
              KpiCard(
                label: 'Open now (urgent)',
                value: '${m.n('requisitions', 'openNow')} (${m.n('requisitions', 'urgentOpen')})',
                icon: Icons.priority_high_rounded,
                warn: m.n('requisitions', 'urgentOpen') > 0,
                onTap: () => context.go('/app/requisitions'),
              ),
            ]),
            const SizedBox(height: 16),
            _section('Purchasing', [
              KpiCard(label: 'Purchase requests raised', value: '${m.n('purchases', 'requestsRaised')}', icon: Icons.post_add_rounded),
              KpiCard(
                  label: 'Approved (value)',
                  value: '${m.n('purchases', 'requestsApproved')} (${money(m.v('purchases', 'approvedValue'))})',
                  icon: Icons.verified_rounded),
              KpiCard(
                label: 'Awaiting signatures now',
                value: '${m.n('purchases', 'awaitingApprovalNow')}',
                icon: Icons.draw_rounded,
                warn: m.n('purchases', 'awaitingApprovalNow') > 0,
                onTap: () => context.go('/app/purchases'),
              ),
              KpiCard(
                  label: 'Orders issued (value)',
                  value: '${m.n('purchases', 'ordersIssued')} (${money(m.v('purchases', 'orderedValue'))})',
                  icon: Icons.receipt_long_rounded),
              KpiCard(label: 'Orders awaiting delivery', value: '${m.n('purchases', 'ordersAwaitingDelivery')}', icon: Icons.local_shipping_rounded),
            ]),
            const SizedBox(height: 16),
            _section('Deliveries and payments', [
              KpiCard(label: 'Deliveries received', value: '${m.n('deliveries', 'received')}', icon: Icons.inventory_rounded),
              KpiCard(
                label: 'Deliveries waiting now',
                value: '${m.n('deliveries', 'awaitingActionNow')}',
                icon: Icons.pending_actions_rounded,
                onTap: () => context.go('/app/deliveries'),
              ),
              KpiCard(
                  label: 'Paid (amount)',
                  value: '${m.n('payments', 'vouchersPaid')} (${money(m.v('payments', 'amountPaid'))})',
                  icon: Icons.payments_rounded),
              KpiCard(
                label: 'Vouchers to authorise / to pay',
                value: '${m.n('payments', 'awaitingAuthorisationNow')} / ${m.n('payments', 'authorisedNotPaidNow')}',
                icon: Icons.approval_rounded,
                onTap: () => context.go('/app/payments'),
              ),
              KpiCard(
                label: 'Advances out (amount)',
                value: '${m.n('payments', 'advancesOpen')} (${money(m.v('payments', 'advancesOutstanding'))})',
                icon: Icons.handshake_rounded,
                onTap: () => context.go('/app/advances'),
              ),
            ]),
            const SizedBox(height: 16),
            _section('Stock', [
              KpiCard(label: 'Issue notes', value: '${m.n('stock', 'issues')}', icon: Icons.outbox_rounded),
              KpiCard(
                label: 'Items at or below re-order level',
                value: '${m.n('stock', 'itemsAtOrBelowReorder')}',
                icon: Icons.trending_down_rounded,
                warn: m.n('stock', 'itemsAtOrBelowReorder') > 0,
                onTap: () => context.go('/app/stock'),
              ),
              KpiCard(
                label: 'Items without stock levels',
                value: '${m.n('stock', 'itemsWithoutLevels')}',
                icon: Icons.rule_rounded,
                warn: m.n('stock', 'itemsWithoutLevels') > 0,
              ),
            ]),
          ]),
        ),
      ],
    );
  }

  Widget _section(String title, List<Widget> cards) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Builder(builder: (c) => Text(title, style: Theme.of(c).textTheme.titleLarge?.copyWith(color: onCanvas(c)))),
        const SizedBox(height: 8),
        ResponsiveGrid(minWidth: 230, children: cards),
      ]);

  Widget _compliance(BuildContext context, ManagementSummary m) {
    final counts = m.exceptionCounts;
    final all = m.exceptions;
    final shown = _kind == null ? all : all.where((e) => e.kind == _kind).toList();
    final total = m.exceptionTotal;
    return Panel(
      title: total == 0 ? 'BOP compliance: nothing to follow up' : 'BOP compliance: $total to follow up',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Quotations and acquittals are checked for the period; slow approvals, overdue cash and stock levels as of today.'),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          ChoiceChip(label: Text('All $total'), selected: _kind == null, onSelected: (_) => setState(() => _kind = null)),
          for (final e in counts.entries)
            ChoiceChip(
              avatar: e.value > 0 ? const Icon(Icons.warning_amber_rounded, size: 16) : const Icon(Icons.check_rounded, size: 16),
              label: Text('${Compliance.labels[e.key] ?? e.key} ${e.value}'),
              selected: _kind == e.key,
              onSelected: e.value == 0 ? null : (_) => setState(() => _kind = e.key),
            ),
        ]),
        if (shown.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: Icon(Icons.flag_rounded, color: Theme.of(context).colorScheme.error),
              title: Text('${shown[i].reference}: ${shown[i].label}'),
              subtitle: Text('${shown[i].detail}\n${shown[i].rule}'),
              isThreeLine: true,
              trailing: shown[i].link.isEmpty ? null : const Icon(Icons.chevron_right_rounded),
              onTap: shown[i].link.startsWith('/app/') ? () => context.go(shown[i].link) : null,
            ),
          ],
          if (all.length < total)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Showing the first ${all.length}. Narrow the period to see the rest.'),
            ),
        ],
      ]),
    );
  }
}
