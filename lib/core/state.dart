import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/issuing/issue_stock_dialog.dart';
import 'api.dart';
import 'models.dart';
import 'student_store.dart' show refreshStudents;
import 'user_store.dart' show roleLabel;

// ---------------------------------------------------------------------------
// Device settings: server address and who is using the app
// ---------------------------------------------------------------------------
final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('prefs not loaded'));

class ApiBaseNotifier extends Notifier<String> {
  @override
  String build() => ref.read(prefsProvider).getString('api_base') ?? kDefaultApiBase;
  void set(String v) {
    state = v.trim();
    ref.read(prefsProvider).setString('api_base', state);
  }
}

final apiBaseProvider = NotifierProvider<ApiBaseNotifier, String>(ApiBaseNotifier.new);
final apiProvider = Provider<ApiClient>((ref) => ApiClient(
  ref.watch(apiBaseProvider),
  token: ref.watch(sessionProvider.select((s) => s?.token)),
  onUnauthorized: () => ref.read(sessionProvider.notifier).logout(),
));

class Session {
  const Session(
      this.name,
      this.role, {
        this.department = '',
        this.userId,
        this.username = '',
        this.roleCode = '',
        this.token = '',
        this.passwordExpiresOn,
      });
  final String name;
  final Role role; // what the app shows (mapped from the backend role)
  final String department; // assigned by the System Administrator (may be empty)
  final int? userId;
  final String username;
  final String roleCode; // backend role, e.g. SUPER_ADMIN, SYSTEM_ADMIN, STOCK_CONTROLLER
  final String token; // JWT sent as a Bearer token

  /// Administrators' passwords expire (60 days); null for other accounts.
  final DateTime? passwordExpiresOn;

  /// Days left before the password expires, or null when it does not expire.
  int? get passwordDaysLeft {
    final e = passwordExpiresOn;
    if (e == null) return null;
    final today = DateTime.now();
    return DateTime(e.year, e.month, e.day).difference(DateTime(today.year, today.month, today.day)).inDays;
  }

  bool get isAdmin => roleCode == 'SUPER_ADMIN' || roleCode == 'SYSTEM_ADMIN';

  /// Name shown in the UI. SUPER_ADMIN and SYSTEM_ADMIN use the same admin screens
  /// but are different roles, so the title tells them apart.
  /// Shows the user's real backend role (e.g. "Driver", "Chef"), not the
  /// screen set it is mapped to (several roles share the Requester screens).
  String get roleTitle => roleCode.isEmpty ? role.label : roleLabel(roleCode);

  /// True when [officer] (a requisition's requestingOfficer) is this user.
  /// The backend records the login username (from the JWT), while older
  /// records or other clients may hold the display name, so accept either.
  bool owns(String officer) {
    final o = officer.trim().toLowerCase();
    if (o.isEmpty) return false;
    return (username.trim().isNotEmpty && o == username.trim().toLowerCase()) || o == name.trim().toLowerCase();
  }
}

class SessionNotifier extends Notifier<Session?> {
  @override
  Session? build() {
    final p = ref.read(prefsProvider);
    final n = p.getString('user_name');
    final r = p.getString('user_role');
    final token = p.getString('auth_token') ?? '';
    final expires = p.getInt('auth_expires') ?? 0;
    if (n == null || r == null || token.isEmpty) return null;
    if (DateTime.now().millisecondsSinceEpoch >= expires) {
      _clear(p); // token expired while the app was closed
      return null;
    }
    final role = Role.values.where((x) => x.name == r);
    if (role.isEmpty) return null;
    return Session(
      n,
      role.first,
      department: p.getString('user_dept') ?? '',
      userId: p.getInt('user_id'),
      username: p.getString('user_username') ?? '',
      roleCode: p.getString('user_role_code') ?? '',
      token: token,
      passwordExpiresOn: _expiry(p.getInt('pw_expires_on')),
    );
  }

  static DateTime? _expiry(int? ms) => ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);

  /// Stores the result of POST /api/auth/login.
  void login({
    required String name,
    required Role role,
    required String roleCode,
    required int userId,
    required String username,
    required String token,
    required int expiresInSeconds,
    String department = '',
    int? passwordExpiresInDays,
  }) {
    final p = ref.read(prefsProvider);
    p.setString('user_name', name.trim());
    p.setString('user_role', role.name);
    p.setString('user_role_code', roleCode);
    p.setString('user_dept', department.trim());
    p.setString('user_username', username);
    p.setInt('user_id', userId);
    p.setString('auth_token', token);
    p.setInt('auth_expires', DateTime.now().millisecondsSinceEpoch + expiresInSeconds * 1000);
    final pwExpires = passwordExpiresInDays == null ? null : DateTime.now().add(Duration(days: passwordExpiresInDays));
    if (pwExpires == null) {
      p.remove('pw_expires_on');
    } else {
      p.setInt('pw_expires_on', pwExpires.millisecondsSinceEpoch);
    }
    state = Session(
      name.trim(),
      role,
      department: department.trim(),
      userId: userId,
      username: username,
      roleCode: roleCode,
      token: token,
      passwordExpiresOn: pwExpires,
    );
  }

  /// Signs this device out on the server too (its token stops working), then locally.
  /// The device then no longer counts towards the 3-device limit.
  Future<void> signOut() async {
    final s = state;
    if (s != null && s.token.isNotEmpty) {
      try {
        await ApiClient(ref.read(apiBaseProvider), token: s.token).post('/api/auth/logout');
      } catch (_) {
        // signed out locally anyway; the server token expires on its own
      }
    }
    logout();
  }

  void logout() {
    _clear(ref.read(prefsProvider));
    state = null;
  }

  static void _clear(SharedPreferences p) {
    for (final k in [
      'user_name', 'user_role', 'user_role_code', 'user_dept', 'user_username', 'user_id', 'auth_token', 'auth_expires',
      'pw_expires_on',
    ]) {
      p.remove(k);
    }
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, Session?>(SessionNotifier.new);

// ---------------------------------------------------------------------------
// Repository: one method per backend endpoint
// ---------------------------------------------------------------------------
class Repo {
  Repo(this.api);
  final ApiClient api;

  List<T> _list<T>(dynamic v, T Function(Map<String, dynamic>) f) =>
      (v as List? ?? []).whereType<Map>().map((e) => f(Map<String, dynamic>.from(e))).toList();

  // catalogue
  Future<List<Dept>> departments() async => _list(await api.get('/departments'), Dept.fromJson);
  Future<List<Category>> categories() async => _list(await api.get('/categories'), Category.fromJson);
  Future<List<Item>> items() async => _list(await api.get('/items'), Item.fromJson);
  Future<Item> item(int id) async => Item.fromJson(Map<String, dynamic>.from(await api.get('/items/$id') as Map));
  Future<List<Item>> itemsByCategory(int categoryId) async =>
      _list(await api.get('/items/category/$categoryId'), Item.fromJson);
  Future<List<Item>> itemsByDepartment(int departmentId) async =>
      _list(await api.get('/items/department/$departmentId'), Item.fromJson);
  Future<List<Location>> locations() async => _list(await api.get('/stock-locations'), Location.fromJson);
  Future<Location> location(int id) async =>
      Location.fromJson(Map<String, dynamic>.from(await api.get('/stock-locations/$id') as Map));
  Future<void> createLocation(String name, String description) =>
      api.post('/stock-locations', body: {'name': name, 'description': description});
  Future<void> updateLocation(int id, String name, String description) =>
      api.put('/stock-locations/$id', body: {'name': name, 'description': description});
  Future<void> deactivateLocation(int id) => api.patch('/stock-locations/$id/deactivate');
  Future<void> createDepartment(String name, String description) =>
      api.post('/departments', body: {'name': name, 'description': description});
  Future<Dept> department(int id) async => Dept.fromJson(Map<String, dynamic>.from(await api.get('/departments/$id') as Map));
  Future<void> updateDepartment(int id, String name, String description) =>
      api.put('/departments/$id', body: {'name': name, 'description': description});
  Future<void> createCategory(String name, String description, int departmentId) =>
      api.post('/categories', body: {'name': name, 'description': description, 'departmentId': departmentId});
  Future<Category> category(int id) async => Category.fromJson(Map<String, dynamic>.from(await api.get('/categories/$id') as Map));
  Future<List<Category>> categoriesByDepartment(int departmentId) async =>
      _list(await api.get('/categories/department/$departmentId'), Category.fromJson);
  Future<void> updateCategory(int id, String name, String description, int departmentId) =>
      api.put('/categories/$id', body: {'name': name, 'description': description, 'departmentId': departmentId});
  Future<void> deactivateCategory(int id) => api.patch('/categories/$id/deactivate');
  Future<void> createItem({
    required String code,
    required String name,
    required String description,
    required String uom,
    required int categoryId,
    required double minLevel,
    required double reorderLevel,
    required double maxLevel,
  }) =>
      api.post('/items', body: {
        'itemCode': code,
        'name': name,
        'description': description,
        'unitOfMeasure': uom,
        'categoryId': categoryId,
        'minimumStockLevel': minLevel,
        'reorderLevel': reorderLevel,
        'maximumStockLevel': maxLevel,
      });
  Future<void> setStockLevels(int itemId, double min, double reorder, double max) =>
      api.put('/items/$itemId/stock-levels', body: {
        'minimumStockLevel': min,
        'reorderLevel': reorder,
        'maximumStockLevel': max,
      });

  // stock
  Future<List<Balance>> balances() async => _list(await api.get('/stock-balances'), Balance.fromJson);
  Future<Balance> balance(int id) async =>
      Balance.fromJson(Map<String, dynamic>.from(await api.get('/stock-balances/$id') as Map));
  Future<List<Balance>> balancesByLocation(int locationId) async =>
      _list(await api.get('/stock-balances/location/$locationId'), Balance.fromJson);
  Future<List<Balance>> balancesByItem(int itemId) async =>
      _list(await api.get('/stock-balances/item/$itemId'), Balance.fromJson);
  Future<Balance> balanceFor(int itemId, int locationId) async =>
      Balance.fromJson(Map<String, dynamic>.from(await api.get('/stock-balances/item/$itemId/location/$locationId') as Map));
  Future<List<Movement>> movements() async => _list(await api.get('/stock-movements'), Movement.fromJson);
  Future<void> addToStock({
    required int itemId,
    required int locationId,
    required double quantity,
    required String reference,
    required String remarks,
    required String by,
  }) =>
      api.post('/stock-movements/receive', query: {
        'itemId': '$itemId',
        'locationId': '$locationId',
        'quantity': '$quantity',
        'referenceNumber': reference,
        'remarks': remarks,
        'performedBy': by,
      });

  // item requisitions
  Future<List<Requisition>> requisitions() async => _list(await api.get('/requisitions'), Requisition.fromJson);
  Future<Requisition> requisition(int id) async =>
      Requisition.fromJson(Map<String, dynamic>.from(await api.get('/requisitions/$id') as Map));
  Future<void> createRequisition({
    required String department,
    required String officer,
    required String purpose,
    required String budgetLine,
    required List<({int itemId, int qty, String uom, String description})> lines,
    String priority = 'NORMAL',
    String priorityReason = '',
  }) =>
      api.post('/requisitions', body: {
        'requestingDepartment': department,
        'requestingOfficer': officer,
        'purpose': purpose,
        'budgetLine': budgetLine,
        'priority': priority,
        if (priorityReason.trim().isNotEmpty) 'priorityReason': priorityReason.trim(),
        'items': [
          for (final l in lines)
            // Backend DTO: ItemRequisitionLineRequest {itemId, quantity, description}.
            // No stock check: in-stock and out-of-stock items can both be requested.
            {'itemId': l.itemId, 'quantity': l.qty, 'description': l.description}
        ],
      });
  Future<void> storesReview(int id, String by, List<Map<String, dynamic>> lines) =>
      api.put('/requisitions/$id/stores-review', query: {'stockController': by}, body: lines);
  Future<void> submitRequisition(int id, String by) =>
      api.put('/requisitions/$id/submit', query: {'stockController': by});
  Future<void> headApprove(int id, String by, String comments) =>
      api.put('/requisitions/$id/head-approve', query: {'headName': by, 'comments': comments});
  Future<void> headReject(int id, String by, String comments) =>
      api.put('/requisitions/$id/head-reject', query: {'headName': by, 'comments': comments});
  Future<void> omApprove(int id, String by, String comments) =>
      api.put('/requisitions/$id/operations-manager-approve', query: {'operationsManager': by, 'comments': comments});
  Future<void> omReject(int id, String by, String comments) =>
      api.put('/requisitions/$id/operations-manager-reject', query: {'operationsManager': by, 'comments': comments});

  // stock issues
  Future<List<StockIssue>> issues() async => _list(await api.get('/stock-issues'), StockIssue.fromJson);
  Future<StockIssue> issue(int id) async =>
      StockIssue.fromJson(Map<String, dynamic>.from(await api.get('/stock-issues/$id') as Map));
  Future<StockIssue> issueByNumber(String number) async => StockIssue.fromJson(
      Map<String, dynamic>.from(await api.get('/stock-issues/number/${Uri.encodeComponent(number.trim())}') as Map));
  Future<List<StockIssue>> issuesForRequisition(int requisitionId) async =>
      _list(await api.get('/stock-issues/requisition/$requisitionId'), StockIssue.fromJson);
  /// Issues on a signed issue note (FRM-51). The server takes the issuer from the signed-in account.
  Future<void> issueStock(int requisitionId, IssueSubmission note) =>
      api.post('/stock-issues/requisition/$requisitionId', body: note.toJson());

  // purchase requests
  Future<List<PurchaseRequest>> purchaseRequests() async =>
      _list(await api.get('/purchase-requests'), PurchaseRequest.fromJson);
  Future<PurchaseRequest> purchaseRequest(int id) async =>
      PurchaseRequest.fromJson(Map<String, dynamic>.from(await api.get('/purchase-requests/$id') as Map));
  Future<PurchaseRequest> purchaseRequestByNumber(String number) async => PurchaseRequest.fromJson(
      Map<String, dynamic>.from(await api.get('/purchase-requests/number/${Uri.encodeComponent(number.trim())}') as Map));
  Future<PurchaseRequest> purchaseRequestForRequisition(int requisitionId) async => PurchaseRequest.fromJson(
      Map<String, dynamic>.from(await api.get('/purchase-requests/requisition/$requisitionId') as Map));
  Future<List<PurchaseRequest>> purchaseRequestsByStatus(String status) async =>
      _list(await api.get('/purchase-requests/status/$status'), PurchaseRequest.fromJson);
  /// Raised by the Stock Controller as a draft. [body] is PurchaseRequestCreateRequest.
  Future<PurchaseRequest> createPurchaseRequest(Map<String, dynamic> body) async =>
      PurchaseRequest.fromJson(Map<String, dynamic>.from(await api.post('/purchase-requests', body: body) as Map));
  Future<void> updatePurchaseRequest(int id, Map<String, dynamic> body) => api.put('/purchase-requests/$id', body: body);
  Future<void> deletePurchaseRequest(int id) => api.delete('/purchase-requests/$id');
  Future<void> submitPurchaseRequest(int id) => api.post('/purchase-requests/$id/submit');
  Future<void> cancelPurchaseRequest(int id) => api.post('/purchase-requests/$id/cancel');

  /// Signs the step that belongs to the signed-in user. [signature] is a PNG data URL.
  Future<void> approvePurchaseRequest(int id, String signature, String comment) =>
      api.post('/purchase-requests/$id/approve', body: {
        'signature': {'image': signature},
        if (comment.trim().isNotEmpty) 'comment': comment.trim(),
      });
  Future<void> rejectPurchaseRequest(int id, String reason) =>
      api.post('/purchase-requests/$id/reject', body: {'reason': reason.trim()});
  Future<Uint8List> signatureImage(int id) => api.bytes('/signatures/$id/image');

  /// Suggested quantities for every active item.
  Future<List<Recommendation>> recommendations() async =>
      _list(await api.get('/purchase-requests/recommendations', query: {'all': 'true'}), Recommendation.fromJson);

  // quotations
  Future<List<Quotation>> quotations(int purchaseRequestId) async =>
      _list(await api.get('/purchase-requests/$purchaseRequestId/quotations'), Quotation.fromJson);
  Future<void> addQuotation(int purchaseRequestId, Map<String, dynamic> body) =>
      api.post('/purchase-requests/$purchaseRequestId/quotations', body: body);
  Future<void> deleteQuotation(int purchaseRequestId, int id) =>
      api.delete('/purchase-requests/$purchaseRequestId/quotations/$id');
  /// [data] is the file as base64 (PDF, JPEG or PNG, up to 5 MB).
  Future<void> attachQuotationFile(int purchaseRequestId, int id, String fileName, String data) =>
      api.put('/purchase-requests/$purchaseRequestId/quotations/$id/attachment', body: {'fileName': fileName, 'data': data});
  Future<Uint8List> quotationFile(int purchaseRequestId, int id) =>
      api.bytes('/purchase-requests/$purchaseRequestId/quotations/$id/attachment');
  Future<void> removeQuotationFile(int purchaseRequestId, int id) =>
      api.delete('/purchase-requests/$purchaseRequestId/quotations/$id/attachment');

  // payment vouchers (raised and paid by the HOA, signed by OM, OD1 and OD2)
  Future<List<PaymentVoucher>> vouchers() async => _list(await api.get('/payment-vouchers'), PaymentVoucher.fromJson);
  Future<ThreeWayMatch> match(int purchaseOrderId) async => ThreeWayMatch.fromJson(
      Map<String, dynamic>.from(await api.get('/payment-vouchers/match/$purchaseOrderId') as Map));
  Future<void> createVoucher(Map<String, dynamic> body) => api.post('/payment-vouchers', body: body);
  Future<void> cancelVoucher(int id, String reason) =>
      api.post('/payment-vouchers/$id/cancel', body: {'reason': reason.trim()});
  Future<void> authoriseVoucher(int id, String signature, String comment) =>
      api.post('/payment-vouchers/$id/authorise', body: {
        'signature': {'image': signature},
        if (comment.trim().isNotEmpty) 'comment': comment.trim(),
      });
  Future<void> rejectVoucher(int id, String reason) =>
      api.post('/payment-vouchers/$id/reject', body: {'reason': reason.trim()});
  Future<void> payVoucher(int id, Map<String, dynamic> body) => api.post('/payment-vouchers/$id/pay', body: body);

  // HP4 running balance
  Future<Map<String, double>> hp4Balances() async => {
        for (final b in (await api.get('/hp4/balances') as List? ?? []).whereType<Map>())
          '${b['bucket']}': (b['balance'] as num? ?? 0).toDouble(),
      };
  Future<List<Hp4Entry>> hp4Entries() async => _list(await api.get('/hp4/entries'), Hp4Entry.fromJson);
  Future<void> postHp4(Map<String, dynamic> body) => api.post('/hp4/entries', body: body);

  // purchase orders
  Future<List<PurchaseOrder>> purchaseOrders() async =>
      _list(await api.get('/purchase-orders'), PurchaseOrder.fromJson);
  Future<PurchaseOrder> purchaseOrder(int id) async =>
      PurchaseOrder.fromJson(Map<String, dynamic>.from(await api.get('/purchase-orders/$id') as Map));
  Future<PurchaseOrder> purchaseOrderByNumber(String number) async => PurchaseOrder.fromJson(
      Map<String, dynamic>.from(await api.get('/purchase-orders/number/${Uri.encodeComponent(number.trim())}') as Map));
  Future<List<PurchaseOrder>> purchaseOrdersForRequest(int purchaseRequestId) async =>
      _list(await api.get('/purchase-orders/purchase-request/$purchaseRequestId'), PurchaseOrder.fromJson);
  Future<List<PurchaseOrder>> purchaseOrdersByStatus(String status) async =>
      _list(await api.get('/purchase-orders/status/$status'), PurchaseOrder.fromJson);
  Future<void> createPurchaseOrder(Map<String, dynamic> body) => api.post('/purchase-orders', body: body);
  Future<void> issuePo(int id, String by) => api.put('/purchase-orders/$id/issue', query: {'issuedBy': by});
  Future<void> cancelPo(int id, String by, String reason) =>
      api.put('/purchase-orders/$id/cancel', query: {'cancelledBy': by, 'reason': reason});

  // goods received vouchers
  Future<List<Grv>> grvs() async => _list(await api.get('/grvs'), Grv.fromJson);
  Future<Grv> grv(int id) async => Grv.fromJson(Map<String, dynamic>.from(await api.get('/grvs/$id') as Map));
  Future<Grv> grvByNumber(String number) async =>
      Grv.fromJson(Map<String, dynamic>.from(await api.get('/grvs/number/${Uri.encodeComponent(number.trim())}') as Map));
  Future<List<Grv>> grvsForOrder(int purchaseOrderId) async =>
      _list(await api.get('/grvs/purchase-order/$purchaseOrderId'), Grv.fromJson);
  Future<List<Grv>> grvsByStatus(String status) async =>
      _list(await api.get('/grvs/status/$status'), Grv.fromJson);
  Future<void> createGrv(Map<String, dynamic> body) => api.post('/grvs', body: body);
  Future<void> grvSubmit(int id, String by) => api.put('/grvs/$id/submit', query: {'submittedBy': by});
  Future<void> grvVerify(int id, String by, String remarks) =>
      api.put('/grvs/$id/verify', query: {'stockController': by, 'remarks': remarks});
  /// The person who raised the requisition signs for the goods. [signature] is a PNG data URL.
  Future<void> grvSignByRequester(int id, String signature, String remarks) => api.put('/grvs/$id/requester-signature', body: {
        'signature': {'image': signature},
        if (remarks.trim().isNotEmpty) 'remarks': remarks.trim(),
      });
  // Purchase advances (BVC-BOP-FIN-028 s.6)
  Future<List<Advance>> advances() async => _list(await api.get('/advances'), Advance.fromJson);
  Future<Advance> advance(int id) async => Advance.fromJson(Map<String, dynamic>.from(await api.get('/advances/$id') as Map));
  Future<List<Holder>> advanceHolders() async => _list(await api.get('/advances/holders'), Holder.fromJson);
  Future<void> createAdvance(Map<String, dynamic> body) => api.post('/advances', body: body);
  Future<void> advanceVoucher(int id, String expenditureType) =>
      api.post('/advances/$id/voucher', body: {'expenditureType': expenditureType});
  Future<void> advanceGoods(int id, Map<String, dynamic> body) => api.post('/advances/$id/goods', body: body);
  /// The person who raised the requisition signs for goods bought with cash (PROC-003 s.3.6).
  Future<void> signAdvanceGoods(int id, String signature, String remarks) =>
      api.post('/advances/$id/goods/requester-signature', body: {
        'signature': {'image': signature},
        if (remarks.trim().isNotEmpty) 'remarks': remarks.trim(),
      });
  Future<void> acquitAdvance(int id, Map<String, dynamic> body) => api.post('/advances/$id/acquit', body: body);
  Future<void> cancelAdvance(int id, String reason) => api.post('/advances/$id/cancel', body: {'reason': reason});

  // Petty cash (BVC-BOP-FIN-028 s.4)
  Future<PettySummary> pettyCash() async =>
      PettySummary.fromJson(Map<String, dynamic>.from(await api.get('/petty-cash') as Map));
  Future<List<PettySpend>> pettySpends() async => _list(await api.get('/petty-cash/spends'), PettySpend.fromJson);
  Future<void> recordPettySpend(Map<String, dynamic> body) => api.post('/petty-cash/spends', body: body);
  Future<void> acquitPettySpend(int id, Map<String, dynamic> body) =>
      api.post('/petty-cash/spends/$id/acquit', body: body);
  Future<List<PettyRequest>> pettyRequests() async =>
      _list(await api.get('/petty-cash/requests'), PettyRequest.fromJson);
  Future<PettyRequest> pettyRequest(int id) async =>
      PettyRequest.fromJson(Map<String, dynamic>.from(await api.get('/petty-cash/requests/$id') as Map));
  Future<void> createPettyRequest(Map<String, dynamic> body) => api.post('/petty-cash/requests', body: body);
  /// OD1 or OD2 signs FRM-08.
  Future<void> approvePettyRequest(int id, String signature, String comment) =>
      api.post('/petty-cash/requests/$id/approve', body: {
        'signature': {'image': signature},
        if (comment.trim().isNotEmpty) 'comment': comment.trim(),
      });

  // Usage report: issued per item in the last [days] days, and what the next [forDays] days need.
  Future<UsageReport> usage(int days, int forDays) {
    final to = DateTime.now();
    final from = to.subtract(Duration(days: days - 1));
    String d(DateTime x) => '${x.year.toString().padLeft(4, '0')}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
    return api.get('/reports/usage', query: {'from': d(from), 'to': d(to), 'forDays': '$forDays'})
        .then((r) => UsageReport.fromJson(Map<String, dynamic>.from(r as Map)));
  }

  // Public holidays: not working days for the 2-working-day acquittal rule
  Future<List<Holiday>> holidays() async => _list(await api.get('/holidays'), Holiday.fromJson);
  Future<void> addHoliday(DateTime date, String name) => api.post('/holidays', body: {
        'date': '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
        'name': name.trim(),
      });
  Future<void> deleteHoliday(int id) => api.delete('/holidays/$id');
  Future<void> rejectPettyRequest(int id, String reason) =>
      api.post('/petty-cash/requests/$id/reject', body: {'reason': reason});
  Future<void> pettyRequestVouchers(int id, Map<String, dynamic> body) =>
      api.post('/petty-cash/requests/$id/vouchers', body: body);

  // Notifications (bell)
  Future<List<AppNotification>> notifications({int limit = 50}) async =>
      _list(await api.get('/notifications', query: {'limit': '$limit'}), AppNotification.fromJson);
  Future<int> unreadNotifications() async {
    final r = await api.get('/notifications/unread-count');
    return r is Map && r['unread'] is num ? (r['unread'] as num).toInt() : 0;
  }
  Future<void> markNotificationRead(int id) => api.post('/notifications/$id/read');
  Future<void> markAllNotificationsRead() => api.post('/notifications/read-all');

  // Audit trail
  Future<AuditResults> audit({String? username, String? resource, String? text, DateTime? from, DateTime? to, int page = 0}) async =>
      AuditResults.fromJson(Map<String, dynamic>.from(await api.get('/audit', query: {
        'username': username,
        'resource': resource,
        'q': text,
        'from': from == null ? null : isoDate(from),
        'to': to == null ? null : isoDate(to),
        'page': '$page',
        'size': '50',
      }) as Map));

  // Signed-in devices (3 per account)
  Future<List<DeviceSession>> mySessions() async => _list(await api.get('/sessions/me'), DeviceSession.fromJson);
  Future<List<DeviceSession>> allSessions() async => _list(await api.get('/sessions'), DeviceSession.fromJson);
  Future<void> endSession(int id) => api.delete('/sessions/$id');

  /// Works without a token, so an expired password can be changed on the sign-in page.
  Future<void> changePassword(String username, String current, String next) => api.post('/api/auth/change-password',
      body: {'username': username, 'currentPassword': current, 'newPassword': next});

  // Management dashboard (SA, System Admin, OM, HOA)
  Future<ManagementSummary> management(DateTime from, DateTime to) async => ManagementSummary.fromJson(
      Map<String, dynamic>.from(await api.get('/reports/management', query: {'from': isoDate(from), 'to': isoDate(to)}) as Map));

  Future<void> grvApprove(int id, String by, String comments) =>
      api.put('/grvs/$id/approve', query: {'operationsManager': by, 'comments': comments});
  Future<void> grvReject(int id, String by, String reason) =>
      api.put('/grvs/$id/reject', query: {'operationsManager': by, 'reason': reason});
}

final repoProvider = Provider<Repo>((ref) => Repo(ref.watch(apiProvider)));

final departmentsP = FutureProvider.autoDispose<List<Dept>>((ref) => ref.watch(repoProvider).departments());
final categoriesP = FutureProvider.autoDispose<List<Category>>((ref) => ref.watch(repoProvider).categories());
final categoriesByDeptP = FutureProvider.autoDispose.family<List<Category>, int>(
        (ref, departmentId) => ref.watch(repoProvider).categoriesByDepartment(departmentId));
final itemsByCategoryP = FutureProvider.autoDispose.family<List<Item>, int>(
        (ref, categoryId) => ref.watch(repoProvider).itemsByCategory(categoryId));
final itemsByDeptP = FutureProvider.autoDispose.family<List<Item>, int>(
        (ref, departmentId) => ref.watch(repoProvider).itemsByDepartment(departmentId));
final itemsP = FutureProvider.autoDispose<List<Item>>((ref) => ref.watch(repoProvider).items());
final locationsP = FutureProvider.autoDispose<List<Location>>((ref) => ref.watch(repoProvider).locations());
final balancesP = FutureProvider.autoDispose<List<Balance>>((ref) => ref.watch(repoProvider).balances());
final movementsP = FutureProvider.autoDispose<List<Movement>>((ref) => ref.watch(repoProvider).movements());
final requisitionsP = FutureProvider.autoDispose<List<Requisition>>((ref) => ref.watch(repoProvider).requisitions());
final requisitionByIdP = FutureProvider.autoDispose.family<Requisition, int>(
        (ref, id) => ref.watch(repoProvider).requisition(id));
final balancesByLocationP = FutureProvider.autoDispose.family<List<Balance>, int>(
        (ref, locationId) => ref.watch(repoProvider).balancesByLocation(locationId));
final balancesByItemP = FutureProvider.autoDispose.family<List<Balance>, int>(
        (ref, itemId) => ref.watch(repoProvider).balancesByItem(itemId));
/// One item at one location. Resolves to an empty list when no record exists yet.
final balanceForP = FutureProvider.autoDispose.family<List<Balance>, (int, int)>((ref, key) async {
  try {
    return [await ref.watch(repoProvider).balanceFor(key.$1, key.$2)];
  } catch (_) {
    return <Balance>[];
  }
});
final issuesByRequisitionP = FutureProvider.autoDispose.family<List<StockIssue>, int>(
        (ref, requisitionId) => ref.watch(repoProvider).issuesForRequisition(requisitionId));
final issuesP = FutureProvider.autoDispose<List<StockIssue>>((ref) => ref.watch(repoProvider).issues());
final prsP = FutureProvider.autoDispose<List<PurchaseRequest>>((ref) => ref.watch(repoProvider).purchaseRequests());
final recommendationsP =
    FutureProvider.autoDispose<List<Recommendation>>((ref) => ref.watch(repoProvider).recommendations());
final signatureImageP =
    FutureProvider.autoDispose.family<Uint8List, int>((ref, id) => ref.watch(repoProvider).signatureImage(id));
final quotationsP = FutureProvider.autoDispose.family<List<Quotation>, int>(
        (ref, purchaseRequestId) => ref.watch(repoProvider).quotations(purchaseRequestId));
final vouchersP = FutureProvider.autoDispose<List<PaymentVoucher>>((ref) => ref.watch(repoProvider).vouchers());
final matchP = FutureProvider.autoDispose.family<ThreeWayMatch, int>(
        (ref, purchaseOrderId) => ref.watch(repoProvider).match(purchaseOrderId));
final hp4BalancesP = FutureProvider.autoDispose<Map<String, double>>((ref) => ref.watch(repoProvider).hp4Balances());
final hp4EntriesP = FutureProvider.autoDispose<List<Hp4Entry>>((ref) => ref.watch(repoProvider).hp4Entries());
final posP = FutureProvider.autoDispose<List<PurchaseOrder>>((ref) => ref.watch(repoProvider).purchaseOrders());
final grvsP = FutureProvider.autoDispose<List<Grv>>((ref) => ref.watch(repoProvider).grvs());
final advancesP = FutureProvider.autoDispose<List<Advance>>((ref) => ref.watch(repoProvider).advances());
final advanceByIdP = FutureProvider.autoDispose.family<Advance, int>((ref, id) => ref.watch(repoProvider).advance(id));
final holdersP = FutureProvider.autoDispose<List<Holder>>((ref) => ref.watch(repoProvider).advanceHolders());
final pettyCashP = FutureProvider.autoDispose<PettySummary>((ref) => ref.watch(repoProvider).pettyCash());
final pettySpendsP = FutureProvider.autoDispose<List<PettySpend>>((ref) => ref.watch(repoProvider).pettySpends());
final pettyRequestsP = FutureProvider.autoDispose<List<PettyRequest>>((ref) => ref.watch(repoProvider).pettyRequests());
final usageP = FutureProvider.autoDispose.family<UsageReport, (int, int)>(
    (ref, k) => ref.watch(repoProvider).usage(k.$1, k.$2));
final holidaysP = FutureProvider.autoDispose<List<Holiday>>((ref) => ref.watch(repoProvider).holidays());
final notificationsP = FutureProvider.autoDispose<List<AppNotification>>((ref) => ref.watch(repoProvider).notifications());
/// Unread count for the bell; the shell reloads it every minute.
final unreadP = FutureProvider.autoDispose<int>((ref) => ref.watch(repoProvider).unreadNotifications());
final mySessionsP = FutureProvider.autoDispose<List<DeviceSession>>((ref) => ref.watch(repoProvider).mySessions());
final allSessionsP = FutureProvider.autoDispose<List<DeviceSession>>((ref) => ref.watch(repoProvider).allSessions());
final managementP = FutureProvider.autoDispose.family<ManagementSummary, (DateTime, DateTime)>(
    (ref, k) => ref.watch(repoProvider).management(k.$1, k.$2));

final pettyRequestByIdP =
    FutureProvider.autoDispose.family<PettyRequest, int>((ref, id) => ref.watch(repoProvider).pettyRequest(id));

final prByIdP = FutureProvider.autoDispose.family<PurchaseRequest, int>((ref, id) => ref.watch(repoProvider).purchaseRequest(id));
final poByIdP = FutureProvider.autoDispose.family<PurchaseOrder, int>((ref, id) => ref.watch(repoProvider).purchaseOrder(id));
final grvByIdP = FutureProvider.autoDispose.family<Grv, int>((ref, id) => ref.watch(repoProvider).grv(id));
final prsByStatusP = FutureProvider.autoDispose.family<List<PurchaseRequest>, String>(
        (ref, status) => ref.watch(repoProvider).purchaseRequestsByStatus(status));
final posByStatusP = FutureProvider.autoDispose.family<List<PurchaseOrder>, String>(
        (ref, status) => ref.watch(repoProvider).purchaseOrdersByStatus(status));
final grvsByStatusP = FutureProvider.autoDispose.family<List<Grv>, String>(
        (ref, status) => ref.watch(repoProvider).grvsByStatus(status));
final grvsForOrderP = FutureProvider.autoDispose.family<List<Grv>, int>(
        (ref, purchaseOrderId) => ref.watch(repoProvider).grvsForOrder(purchaseOrderId));

/// Re-load everything after an action.
void refreshAll(WidgetRef ref) {
  for (final p in [
    departmentsP, categoriesP, itemsP, locationsP, balancesP, movementsP,
    requisitionsP, issuesP, prsP, posP, grvsP, recommendationsP,
    vouchersP, hp4BalancesP, hp4EntriesP, advancesP, holdersP, pettyCashP, pettySpendsP, pettyRequestsP, holidaysP,
    notificationsP, unreadP, mySessionsP, allSessionsP,
  ]) {
    ref.invalidate(p);
  }
  ref.invalidate(quotationsP);
  ref.invalidate(matchP);
  ref.invalidate(categoriesByDeptP);
  ref.invalidate(itemsByCategoryP);
  ref.invalidate(itemsByDeptP);
  ref.invalidate(requisitionByIdP);
  ref.invalidate(issuesByRequisitionP);
  ref.invalidate(balancesByLocationP);
  ref.invalidate(balancesByItemP);
  ref.invalidate(balanceForP);
  ref.invalidate(prByIdP);
  ref.invalidate(poByIdP);
  ref.invalidate(grvByIdP);
  ref.invalidate(prsByStatusP);
  ref.invalidate(posByStatusP);
  ref.invalidate(grvsByStatusP);
  ref.invalidate(grvsForOrderP);
  ref.invalidate(advanceByIdP);
  ref.invalidate(pettyRequestByIdP);
  ref.invalidate(managementP);
  refreshStudents(ref);
}

/// yyyy-MM-dd for query parameters.
String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Total on hand per item id (all locations).
Map<int, double> onHandByItem(List<Balance> balances) {
  final m = <int, double>{};
  for (final b in balances) {
    m[b.item.id] = (m[b.item.id] ?? 0) + b.qty;
  }
  return m;
}