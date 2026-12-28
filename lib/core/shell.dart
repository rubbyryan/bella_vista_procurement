import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'models.dart';
import 'state.dart';
import 'student_store.dart' show canSeeDiners, canSeeStudents, canSeeUniforms;
import 'theme/bv_theme.dart';
import 'widgets.dart';

class NavItem {
  const NavItem(this.path, this.label, this.icon);
  final String path;
  final String label;
  final IconData icon;
}

const _dash = NavItem('/app/dashboard', 'Dashboard', Icons.dashboard_rounded);
const _req = NavItem('/app/requisitions', 'Requisitions', Icons.description_rounded);
const _pur = NavItem('/app/purchases', 'Purchases', Icons.shopping_cart_rounded);
const _pay = NavItem('/app/payments', 'Payments', Icons.payments_rounded);
const _del = NavItem('/app/deliveries', 'Deliveries', Icons.local_shipping_rounded);
const _adv = NavItem('/app/advances', 'Advances', Icons.handshake_rounded);
const _petty = NavItem('/app/petty-cash', 'Petty cash', Icons.savings_rounded);
const _students = NavItem('/app/students', 'Students', Icons.school_rounded);
const _studentPay = NavItem('/app/student-payments', 'Student payments', Icons.point_of_sale_rounded);
const _diners = NavItem('/app/diners', 'Student diners', Icons.restaurant_rounded);
const _uniforms = NavItem('/app/uniforms', 'Uniforms', Icons.checkroom_rounded);
const _stock = NavItem('/app/stock', 'Stock', Icons.inventory_2_rounded);
const _cat = NavItem('/app/catalogue', 'Catalogue', Icons.category_rounded);
const _items = NavItem('/app/items', 'Items', Icons.list_alt_rounded);
const _locs = NavItem('/app/locations', 'Locations', Icons.place_rounded);
const _dep = NavItem('/app/departments', 'Departments', Icons.apartment_rounded);
const _cats = NavItem('/app/categories', 'Categories', Icons.folder_copy_rounded);
const _iss = NavItem('/app/issues', 'Stock issues', Icons.outbox_rounded);
const _bal = NavItem('/app/balances', 'Stock balances', Icons.inventory_rounded);
const _use = NavItem('/app/usage', 'Usage', Icons.insights_rounded);
const _catalogue = NavItem('/app/items', 'Catalogue', Icons.menu_book_rounded); // read-only view for requesters
const _usr = NavItem('/app/users', 'Users', Icons.group_rounded);
const _hol = NavItem('/app/holidays', 'Holidays', Icons.event_busy_rounded);
const _set = NavItem('/app/settings', 'Settings', Icons.settings_rounded);
const _mgmt = NavItem('/app/management', 'Management', Icons.query_stats_rounded);
const _audit = NavItem('/app/audit', 'Audit trail', Icons.history_rounded);
const _sess = NavItem('/app/sessions', 'Devices', Icons.devices_rounded);
const _roles = NavItem('/app/roles', 'Roles', Icons.badge_rounded);

/// Every page except user administration.
const _everything = [_dash, _req, _pur, _pay, _adv, _del, _stock, _bal, _use, _iss, _cat, _dep, _cats, _items, _locs, _set];

/// The same, with petty cash for its custodian (OM), the HOA and the approvers.
const _withPettyCash = [_dash, _req, _pur, _pay, _adv, _petty, _del, _stock, _bal, _use, _iss, _cat, _dep, _cats, _items, _locs, _set];

/// Menu items depend on the role. Stores, Head, Operations Manager, OD1, OD2, the
/// Responsible Authority and the Head Office Admin see every page; only the Stores Controller can
/// change catalogue data, and only a Requester can create requisitions.
///
/// The student pages also depend on the account role ([roleCode]): the FRO, Chef and Boarding Master
/// share the Requester screens. They come right after the dashboard for the FRO, last for the others.
List<NavItem> navFor(Role r, [String roleCode = '']) {
  final base = _navFor(r);
  final extra = [
    if (canSeeStudents(r, roleCode)) ...[_students, _studentPay],
    if (canSeeUniforms(r)) _uniforms,
    if (canSeeDiners(r, roleCode)) _diners,
  ];
  if (extra.isEmpty) return base;
  final at = roleCode == 'FRO' ? 1 : base.indexOf(_set);
  return [...base.take(at), ...extra, ...base.skip(at)];
}

List<NavItem> _navFor(Role r) => switch (r) {
  Role.requester => const [_dash, _req, _adv, _cats, _catalogue, _set], // their own advances only
  Role.stores => _everything,
  // The Operations Manager and Head of Accounts also get the management summary and the audit trail.
  Role.om || Role.hoa => [..._withPettyCash.where((n) => n != _set), _mgmt, _audit, _set],
  Role.head || Role.od1 || Role.od2 || Role.ra => _withPettyCash,
  Role.security => const [_dash, _del, _set],
  Role.admin => const [_dash, _mgmt, _usr, _roles, _sess, _hol, _audit, _set],
};

bool canOpen(Role r, String path, [String roleCode = '']) {
  if (path.startsWith('/app/notifications')) return true; // everyone has a bell
  final nav = navFor(r, roleCode);
  // Receiving a delivery starts on the purchase order page, so anyone who
  // records deliveries (e.g. Security) may open a purchase order.
  if (path.startsWith('/app/purchase-orders/')) {
    return nav.any((n) => n.path == '/app/purchases' || n.path == '/app/deliveries');
  }
  if (path.startsWith('/app/purchase-')) return nav.any((n) => n.path == '/app/purchases');
  return nav.any((n) => path.startsWith(n.path));
}

class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;

  Color _sidebarColor(BuildContext c) {
    if (isPrimaryMode(c)) return const Color(0xFF1F2870);
    if (isDarkMode(c)) return const Color(0xFF0A0B1B);
    return BVColors.blue;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider);
    if (me == null) return const Scaffold(body: SizedBox());
    final w = MediaQuery.sizeOf(context).width;
    final items = navFor(me.role, me.roleCode);
    final isPhone = w < 600;
    // Phone bottom bar: up to 4 pages, then "More" (opens the full menu) when
    // the role has more pages than fit, otherwise "Me" (Settings).
    final nonSettings = items.where((n) => !n.path.endsWith('settings')).toList();
    final hasMore = nonSettings.length > 4;
    final mobileItems = <NavItem>[
      ...nonSettings.take(4),
      hasMore ? const NavItem('#more', 'More', Icons.menu_rounded) : items.last,
    ];

    String normalised() {
      if (location.startsWith('/app/purchase-')) return '/app/purchases';
      return location;
    }

    int selected(List<NavItem> list) {
      var best = -1, len = -1;
      for (var i = 0; i < list.length; i++) {
        if (normalised().startsWith(list[i].path) && list[i].path.length > len) {
          best = i;
          len = list[i].path.length;
        }
      }
      return best;
    }

    final appBar = AppBar(
      automaticallyImplyLeading: false,
      leading: isPhone
          ? Builder(
              builder: (c) => IconButton(
                tooltip: 'Menu',
                icon: const Icon(Icons.menu_rounded),
                onPressed: () => Scaffold.of(c).openDrawer(),
              ),
            )
          : null,
      titleSpacing: isPhone ? 0 : 12,
      title: Row(children: [
        const LogoBadge(size: 34),
        const SizedBox(width: 10),
        Flexible(child: Text(w < 420 ? 'Procurement' : 'Bella Vista Procurement', overflow: TextOverflow.ellipsis)),
      ]),
      actions: [
        const _Bell(),
        IconButton(
          tooltip: 'Refresh data',
          onPressed: () {
            refreshAll(ref);
            snack(context, 'Refreshed.');
          },
          icon: const Icon(Icons.refresh_rounded),
        ),
        PopupMenuButton<String>(
          tooltip: me.name,
          onSelected: (v) {
            if (v == 'settings') context.go('/app/settings');
            if (v == 'out') ref.read(sessionProvider.notifier).signOut();
          },
          itemBuilder: (_) => [
            PopupMenuItem(enabled: false, child: Text('${me.name}\n${me.roleTitle}')),
            const PopupMenuItem(value: 'settings', child: Text('Settings')),
            const PopupMenuItem(value: 'out', child: Text('Sign out')),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: CircleAvatar(
              radius: 16,
              backgroundColor: Theme.of(context).colorScheme.secondary,
              child: Text(me.name.isEmpty ? '?' : me.name[0].toUpperCase(),
                  style: TextStyle(fontFamily: 'Poppins', color: Theme.of(context).colorScheme.onSecondary)),
            ),
          ),
        ),
      ],
    );

    Widget nav;
    if (w >= 1024) {
      final sel = selected(items);
      nav = Container(
        width: 220,
        color: _sidebarColor(context),
        child: Column(children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(top: 12, bottom: 8),
              children: [
                for (var i = 0; i < items.length; i++)
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => context.go(items[i].path),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        color: i == sel ? Colors.white.withValues(alpha: 0.16) : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(children: [
                        Icon(items[i].icon, color: Colors.white, size: 20),
                        const SizedBox(width: 12),
                        Text(items[i].label, style: const TextStyle(color: Colors.white, fontFamily: 'Poppins', fontSize: 14)),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: BVColors.orange,
                child: Text(me.name.isEmpty ? '?' : me.name[0].toUpperCase(), style: const TextStyle(color: BVColors.ink, fontSize: 12)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(me.roleTitle, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12)),
              ),
            ]),
          ),
        ]),
      );
    } else if (w >= 600) {
      final sel = selected(items);
      nav = SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: MediaQuery.sizeOf(context).height - 56),
          child: IntrinsicHeight(
            child: NavigationRail(
              selectedIndex: sel < 0 ? null : sel,
              labelType: NavigationRailLabelType.all,
              onDestinationSelected: (i) => context.go(items[i].path),
              destinations: [for (final n in items) NavigationRailDestination(icon: Icon(n.icon), label: Text(n.label))],
            ),
          ),
        ),
      );
    } else {
      nav = const SizedBox.shrink();
    }

    // Phone drawer: every page this role can open.
    Widget? drawer;
    if (isPhone) {
      final dsel = selected(items);
      drawer = Drawer(
        backgroundColor: _sidebarColor(context),
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(children: [
                const LogoBadge(size: 34),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(me.name, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontFamily: 'Poppins', fontWeight: FontWeight.w600)),
                    Text(me.roleTitle, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 12)),
                  ]),
                ),
              ]),
            ),
            const Divider(color: Colors.white24),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 4),
                children: [
                  for (var i = 0; i < items.length; i++)
                    Builder(builder: (c) => ListTile(
                      leading: Icon(items[i].icon, color: Colors.white),
                      title: Text(items[i].label, style: const TextStyle(color: Colors.white, fontFamily: 'Poppins', fontSize: 14)),
                      selected: i == dsel,
                      selectedTileColor: Colors.white.withValues(alpha: 0.16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      onTap: () {
                        Navigator.of(c).pop(); // close the drawer
                        context.go(items[i].path);
                      },
                    )),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.logout_rounded, color: Colors.white),
              title: const Text('Sign out', style: TextStyle(color: Colors.white)),
              onTap: () => ref.read(sessionProvider.notifier).signOut(),
            ),
          ]),
        ),
      );
    }

    var sel = selected(mobileItems);
    // On a page that is only in the drawer, highlight "More".
    if (sel < 0 && hasMore) sel = mobileItems.length - 1;
    return Scaffold(
      appBar: appBar,
      drawer: drawer,
      body: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        nav,
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (me.passwordDaysLeft != null && me.passwordDaysLeft! <= 7) _PasswordBanner(me.passwordDaysLeft!),
            Expanded(child: child),
          ]),
        ),
      ]),
      bottomNavigationBar: isPhone
          ? Builder(
              builder: (c) => NavigationBar(
                selectedIndex: sel < 0 ? 0 : sel,
                onDestinationSelected: (i) {
                  final n = mobileItems[i];
                  if (n.path == '#more') {
                    Scaffold.of(c).openDrawer();
                  } else {
                    context.go(n.path);
                  }
                },
                destinations: [
                  for (final n in mobileItems)
                    NavigationDestination(icon: Icon(n.icon), label: n.path.endsWith('settings') ? 'Me' : n.label),
                ],
              ),
            )
          : null,
    );
  }
}

/// Notification bell with the unread count, checked every minute.
class _Bell extends ConsumerStatefulWidget {
  const _Bell();
  @override
  ConsumerState<_Bell> createState() => _BellState();
}

class _BellState extends ConsumerState<_Bell> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted) ref.invalidate(unreadP);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = ref.watch(unreadP).valueOrNull ?? 0;
    return IconButton(
      tooltip: n == 0 ? 'Notifications' : '$n unread notification${n == 1 ? '' : 's'}',
      onPressed: () {
        ref.invalidate(notificationsP);
        context.go('/app/notifications');
      },
      icon: Badge(
        isLabelVisible: n > 0,
        label: Text(n > 99 ? '99+' : '$n'),
        child: Icon(n > 0 ? Icons.notifications_active_rounded : Icons.notifications_none_rounded),
      ),
    );
  }
}

/// Shown to administrators in the last week before their password expires.
class _PasswordBanner extends StatelessWidget {
  const _PasswordBanner(this.days);
  final int days;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final when = days <= 0 ? 'today' : 'in $days day${days == 1 ? '' : 's'}';
    return Material(
      color: t.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          Icon(Icons.lock_clock_rounded, color: t.colorScheme.onErrorContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text('Your password expires $when. Change it now to avoid being locked out at sign-in.',
                style: TextStyle(color: t.colorScheme.onErrorContainer)),
          ),
          TextButton(onPressed: () => context.go('/app/settings'), child: const Text('Change password')),
        ]),
      ),
    );
  }
}
