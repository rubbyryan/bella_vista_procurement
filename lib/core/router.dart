import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/admin/catalogue_page.dart';
import '../features/admin/categories_page.dart';
import '../features/admin/departments_page.dart';
import '../features/admin/items_page.dart';
import '../features/stock/stock_balances_page.dart';
import '../features/issuing/stock_issues_page.dart';
import '../features/admin/locations_page.dart';
import '../features/admin/holidays_page.dart';
import '../features/admin/users_page.dart';
import '../features/admin/settings_page.dart';
import '../features/admin/sessions_page.dart';
import '../features/audit/audit_page.dart';
import '../features/dashboard/management_page.dart';
import '../features/notifications/notifications_page.dart';
import '../features/roles/roles_page.dart';
import '../features/auth/auth_page.dart';
import '../features/cash/advance_detail_page.dart';
import '../features/cash/advances_page.dart';
import '../features/cash/petty_cash_page.dart';
import '../features/cash/petty_request_page.dart';
import '../features/dashboard/dashboard_page.dart';
import '../features/delivery/grv_detail_page.dart';
import '../features/delivery/grvs_page.dart';
import '../features/landing/landing_page.dart';
import '../features/payments/payments_page.dart';
import '../features/payments/voucher_detail_page.dart';
import '../features/purchases/po_detail_page.dart';
import '../features/purchases/pr_detail_page.dart';
import '../features/purchases/purchases_page.dart';
import '../features/requisitions/new_requisition_page.dart';
import '../features/requisitions/requisition_detail_page.dart';
import '../features/requisitions/requisitions_page.dart';
import '../features/stock/stock_page.dart';
import '../features/stock/usage_page.dart';
import '../features/students/diners_page.dart';
import '../features/students/student_money_page.dart';
import '../features/students/student_page.dart';
import '../features/students/students_page.dart';
import '../features/students/uniforms_page.dart';
import 'shell.dart';
import 'state.dart';

final routerProvider = Provider<GoRouter>((ref) {
  // Re-run the redirect only when somebody signs in or out.
  final signedIn = ValueNotifier<bool>(ref.read(sessionProvider) != null);
  ref.listen(sessionProvider, (_, next) => signedIn.value = next != null);
  ref.onDispose(signedIn.dispose);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: signedIn,
    redirect: (context, state) {
      final me = ref.read(sessionProvider);
      final loc = state.uri.path;
      if (loc.startsWith('/app')) {
        if (me == null) return '/auth';
        if (!canOpen(me.role, loc, me.roleCode)) return '/app/dashboard';
      } else if (loc == '/auth' && me != null) {
        return '/app/dashboard';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/', builder: (_, __) => const LandingPage()),
      GoRoute(path: '/auth', builder: (_, __) => const AuthPage()),
      ShellRoute(
        builder: (context, state, child) => AppShell(location: state.uri.path, child: child),
        routes: [
          GoRoute(path: '/app/dashboard', builder: (_, __) => const DashboardPage()),
          GoRoute(path: '/app/requisitions', builder: (_, __) => const RequisitionsPage()),
          GoRoute(path: '/app/requisitions/new', builder: (_, __) => const NewRequisitionPage()),
          GoRoute(
            path: '/app/requisitions/:id',
            builder: (_, s) => RequisitionDetailPage(id: int.tryParse(s.pathParameters['id'] ?? '') ?? 0),
          ),
          GoRoute(path: '/app/purchases', builder: (_, s) => PurchasesPage(initialTab: s.uri.queryParameters['tab'])),
          GoRoute(
            path: '/app/purchase-requests/:id',
            builder: (_, s) => PrDetailPage(id: int.tryParse(s.pathParameters['id'] ?? '') ?? 0),
          ),
          GoRoute(
            path: '/app/purchase-orders/:id',
            builder: (_, s) => PoDetailPage(id: int.tryParse(s.pathParameters['id'] ?? '') ?? 0),
          ),
          GoRoute(path: '/app/payments', builder: (_, __) => const PaymentsPage()),
          GoRoute(
            path: '/app/payments/:id',
            builder: (_, s) => VoucherDetailPage(id: int.tryParse(s.pathParameters['id'] ?? '') ?? 0),
          ),
          GoRoute(path: '/app/advances', builder: (_, __) => const AdvancesPage()),
          GoRoute(
            path: '/app/advances/:id',
            builder: (_, s) => AdvanceDetailPage(id: int.tryParse(s.pathParameters['id'] ?? '') ?? 0),
          ),
          GoRoute(path: '/app/petty-cash', builder: (_, __) => const PettyCashPage()),
          GoRoute(
            path: '/app/petty-cash/requests/:id',
            builder: (_, s) => PettyRequestPage(id: int.tryParse(s.pathParameters['id'] ?? '') ?? 0),
          ),
          GoRoute(path: '/app/students', builder: (_, __) => const StudentsPage()),
          GoRoute(
            path: '/app/students/:id',
            builder: (_, s) => StudentPage(id: int.tryParse(s.pathParameters['id'] ?? '') ?? 0),
          ),
          GoRoute(path: '/app/student-payments', builder: (_, s) => StudentMoneyPage(
              key: ValueKey(s.uri.queryParameters['tab']), initialTab: s.uri.queryParameters['tab'])),
          GoRoute(path: '/app/diners', builder: (_, __) => const DinersPage()),
          GoRoute(path: '/app/uniforms', builder: (_, __) => const UniformsPage()),
          GoRoute(path: '/app/deliveries', builder: (_, __) => const GrvsPage()),
          GoRoute(
            path: '/app/deliveries/:id',
            builder: (_, s) => GrvDetailPage(id: int.tryParse(s.pathParameters['id'] ?? '') ?? 0),
          ),
          GoRoute(path: '/app/stock', builder: (_, __) => const StockPage()),
          GoRoute(path: '/app/usage', builder: (_, __) => const UsagePage()),
          GoRoute(path: '/app/catalogue', builder: (_, __) => const CataloguePage()),
          GoRoute(path: '/app/departments', builder: (_, __) => const DepartmentsPage()),
          GoRoute(path: '/app/categories', builder: (_, __) => const CategoriesPage()),
          GoRoute(path: '/app/items', builder: (_, __) => const ItemsPage()),
          GoRoute(path: '/app/balances', builder: (_, __) => const StockBalancesPage()),
          GoRoute(path: '/app/issues', builder: (_, __) => const StockIssuesPage()),
          GoRoute(path: '/app/locations', builder: (_, __) => const LocationsPage()),
          GoRoute(path: '/app/users', builder: (_, __) => const UsersPage()),
          GoRoute(path: '/app/holidays', builder: (_, __) => const HolidaysPage()),
          GoRoute(path: '/app/settings', builder: (_, __) => const SettingsPage()),
          GoRoute(path: '/app/notifications', builder: (_, __) => const NotificationsPage()),
          GoRoute(path: '/app/audit', builder: (_, __) => const AuditPage()),
          GoRoute(path: '/app/management', builder: (_, __) => const ManagementPage()),
          GoRoute(path: '/app/sessions', builder: (_, __) => const SessionsPage()),
          GoRoute(path: '/app/roles', builder: (_, __) => const RolesPage()),
        ],
      ),
    ],
  );
});
