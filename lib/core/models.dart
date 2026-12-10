import 'theme/bv_theme.dart';

// ---------------------------------------------------------------------------
// Tolerant JSON helpers (the Spring backend returns entities directly)
// ---------------------------------------------------------------------------
double _d(dynamic v) => v is num ? v.toDouble() : (double.tryParse('$v') ?? 0);
int _i(dynamic v) => v is num ? v.toInt() : (int.tryParse('$v') ?? 0);
String _s(dynamic v) => v == null ? '' : '$v';
String? _sn(dynamic v) => v == null || '$v'.isEmpty ? null : '$v';
Map<String, dynamic>? _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : null;
List<T> _l<T>(dynamic v, T Function(Map<String, dynamic>) f) =>
    v is List ? v.whereType<Map>().map((e) => f(Map<String, dynamic>.from(e))).toList() : <T>[];

DateTime? _dt(dynamic v) {
  if (v == null) return null;
  if (v is String) return DateTime.tryParse(v);
  if (v is List && v.length >= 3) {
    return DateTime(_i(v[0]), _i(v[1]), _i(v[2]), v.length > 3 ? _i(v[3]) : 0, v.length > 4 ? _i(v[4]) : 0);
  }
  return null;
}

/// 12 -> "12", 12.5 -> "12.5"
String qty(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

// ---------------------------------------------------------------------------
// Roles. The backend has no login yet: the person picks a name and a role, the
// role only decides which screens and buttons the app shows.
// ---------------------------------------------------------------------------
enum Role { requester, stores, head, om, od1, od2, ra, hoa, security, admin }

/// Roles that see payment vouchers and the HP4 balance (same list as the server).
bool canSeePayments(Role r) => r != Role.requester && r != Role.security && r != Role.admin;

extension RoleX on Role {
  String get label => switch (this) {
        Role.requester => 'Requester',
        Role.stores => 'Stores Controller',
        Role.head => 'Headmaster',
        Role.om => 'Operations Manager',
        Role.od1 => 'Operations Directorate 1 (OD1)',
        Role.od2 => 'Operations Directorate 2 (OD2)',
        Role.ra => 'Responsible Authority (RA)',
        Role.hoa => 'Head Office Admin',
        Role.security => 'Security Officer',
        Role.admin => 'System Administrator',
      };
}

// ---------------------------------------------------------------------------
// Catalogue and stock
// ---------------------------------------------------------------------------
class Dept {
  Dept(this.id, this.name, this.description, [this.active = true]);
  factory Dept.fromJson(Map<String, dynamic> j) =>
      Dept(_i(j['id']), _s(j['name']), _s(j['description']), j['active'] is bool ? j['active'] as bool : true);
  final int id;
  final String name;
  final String description;
  final bool active;
}

class Category {
  Category(this.id, this.name, this.departmentName, this.departmentId, {this.description = '', this.active = true});
  factory Category.fromJson(Map<String, dynamic> j) {
    final d = _m(j['department']);
    return Category(
      _i(j['id']),
      _s(j['name']),
      _s(d?['name'] ?? j['departmentName']),
      _i(d?['id'] ?? j['departmentId']),
      description: _s(j['description']),
      active: j['active'] is bool ? j['active'] as bool : true,
    );
  }
  final int id;
  final String name;
  final String departmentName;
  final int departmentId;
  final String description;
  final bool active;
}

class Item {
  Item({
    required this.id,
    required this.code,
    required this.name,
    required this.uom,
    required this.categoryName,
    required this.departmentName,
    required this.minLevel,
    required this.reorderLevel,
    this.description = '',
    this.categoryId = 0,
    this.active = true,
  });
  factory Item.fromJson(Map<String, dynamic> j) {
    final c = _m(j['category']);
    final d = _m(c?['department']);
    return Item(
      id: _i(j['id']),
      code: _s(j['itemCode']),
      name: _s(j['name']),
      uom: _s(j['unitOfMeasure']),
      categoryName: _s(j['categoryName'] ?? c?['name']),
      departmentName: _s(j['departmentName'] ?? d?['name']),
      minLevel: _d(j['minimumStockLevel']),
      reorderLevel: _d(j['reorderLevel']),
      description: _s(j['description']),
      categoryId: _i(j['categoryId'] ?? c?['id']),
      active: j['active'] is bool ? j['active'] as bool : true,
    );
  }
  final String description;
  final int categoryId;
  final bool active;
  final int id;
  final String code;
  final String name;
  final String uom;
  final String categoryName;
  final String departmentName;
  final double minLevel;
  final double reorderLevel;
  String get label => '$code | $name';
}

class Location {
  Location(this.id, this.name, this.description, [this.active = true]);
  factory Location.fromJson(Map<String, dynamic> j) =>
      Location(_i(j['id']), _s(j['name']), _s(j['description']), j['active'] is bool ? j['active'] as bool : true);
  final int id;
  final String name;
  final String description;
  final bool active;
}

class Balance {
  Balance(this.item, this.location, this.qty, {this.id = 0, this.updated});
  factory Balance.fromJson(Map<String, dynamic> j) => Balance(
      Item.fromJson(_m(j['item']) ?? {}), Location.fromJson(_m(j['location']) ?? {}), _d(j['quantityOnHand']),
      id: _i(j['id']), updated: _dt(j['lastUpdated']));
  final int id;
  final Item item;
  final Location location;
  final double qty;
  final DateTime? updated;
}

class Movement {
  Movement(this.item, this.type, this.qty, this.ref, this.by, this.at, this.remarks, this.to, this.from);
  factory Movement.fromJson(Map<String, dynamic> j) => Movement(
      _s(_m(j['item'])?['name']), _s(j['movementType']), _d(j['quantity']), _s(j['referenceNumber']),
      _s(j['performedBy']), _dt(j['movementDate']), _s(j['remarks']),
      _s(_m(j['destinationLocation'])?['name']), _s(_m(j['sourceLocation'])?['name']));
  final String item;
  final String type;
  final double qty;
  final String ref;
  final String by;
  final DateTime? at;
  final String remarks;
  final String to;
  final String from;
}

// ---------------------------------------------------------------------------
// Item requisition (issue of stock): Requester > Stores > Head > OM > Issue
// ---------------------------------------------------------------------------
StatusKind _kind(String status) {
  switch (status) {
    case 'NEW':
    case 'DRAFT':
    case 'CANCELLED':
      return StatusKind.neutral;
    case 'STORES_REVIEW':
    case 'READY_FOR_ISSUE':
    case 'PARTIALLY_ISSUED':
    case 'ISSUED':
    case 'PARTIALLY_RECEIVED':
    case 'CONVERTED_TO_PO':
    case 'CONVERTED_TO_PURCHASE':
    case 'PENDING_STOCK_VERIFICATION':
    case 'AUTHORISED':
      return StatusKind.inProgress;
    case 'RESOLVED':
    case 'PAID':
    case 'APPROVED':
    case 'FULLY_RECEIVED':
    case 'FULLY_ACCEPTED':
    case 'PARTIALLY_ACCEPTED':
      return StatusKind.success;
    case 'REJECTED':
      return StatusKind.danger;
    default:
      return StatusKind.pending; // PENDING_*, RETURNED_TO_OM
  }
}

String statusLabel(String s) {
  const special = {
    'PENDING_HEAD_APPROVAL': 'Pending Head',
    'PENDING_OM_APPROVAL': 'Pending OM',
    'PENDING_OM_REVIEW': 'Pending OM',
    'PENDING_DIRECTORATE_APPROVAL': 'Pending OD1 / OD2',
    'PENDING_RA_APPROVAL': 'Pending RA',
    'PENDING_STOCK_VERIFICATION': 'Pending verification',
    'PENDING_REQUESTER_SIGNATURE': 'Pending requester',
    'READY_FOR_ISSUE': 'Ready for issue',
    'AUTHORISED': 'Ready to pay',
    'CONVERTED_TO_PO': 'Purchase order raised',
    'RETURNED_TO_OM': 'Returned to OM',
    'STORES_REVIEW': 'Stores review',
    'NEW': 'New',
  };
  if (special.containsKey(s)) return special[s]!;
  final t = s.toLowerCase().replaceAll('_', ' ');
  return t.isEmpty ? '' : t[0].toUpperCase() + t.substring(1);
}

StatusKind statusKind(String s) => _kind(s);

class ReqLine {
  ReqLine({
    required this.id,
    required this.item,
    required this.description,
    required this.quantity,
    required this.uom,
    required this.available,
    required this.recommended,
    required this.shortage,
    required this.remarks,
    required this.verified,
  });
  factory ReqLine.fromJson(Map<String, dynamic> j) => ReqLine(
        id: _i(j['id']),
        // The backend sends the item flat (itemId, itemCode, itemName); newer
        // builds also send a nested 'item'. Read either.
        item: Item.fromJson(_m(j['item']) ??
            {
              'id': j['itemId'],
              'itemCode': j['itemCode'],
              'name': j['itemName'],
              'unitOfMeasure': j['unitOfMeasure'],
            }),
        description: _s(j['description']),
        quantity: _i(j['quantity']),
        uom: _s(j['unitOfMeasure']),
        available: j['quantityAvailable'] == null ? null : _i(j['quantityAvailable']),
        recommended: j['quantityRecommended'] == null ? null : _i(j['quantityRecommended']),
        shortage: j['quantityShortage'] == null ? null : _i(j['quantityShortage']),
        remarks: _s(j['storesRemarks']),
        verified: j['storesVerified'] == true,
      );
  final int id;
  final Item item;
  final String description;
  final int quantity;
  final String uom;
  final int? available;
  final int? recommended;
  final int? shortage;
  final String remarks;
  final bool verified;

  /// Reviewed when Stores could not recommend more than the stock on hand, so the
  /// missing part is only in [shortage]. Since then recommended == available
  /// always means a shortage of zero.
  bool get cappedAtStock => (shortage ?? 0) > 0 && recommended == available;

  /// The most that may ever be issued on this line. Same rule as the server.
  int get issuable {
    final total = (recommended ?? 0) + (cappedAtStock ? shortage! : 0);
    return total < quantity ? total : quantity;
  }
}

class Requisition {
  Requisition({
    required this.id,
    required this.number,
    required this.department,
    required this.officer,
    required this.date,
    required this.purpose,
    required this.status,
    required this.stockController,
    required this.headBy,
    required this.headComments,
    required this.headDate,
    required this.omBy,
    required this.omComments,
    required this.omDate,
    required this.lines,
    this.budgetLine = '',
  });
  final String budgetLine;
  factory Requisition.fromJson(Map<String, dynamic> j) => Requisition(
        id: _i(j['id']),
        number: _s(j['requisitionNumber']),
        department: _s(j['requestingDepartment']),
        officer: _s(j['requestingOfficer']),
        date: _dt(j['requestDate']),
        purpose: _s(j['purpose']),
        budgetLine: _s(j['budgetLine']),
        status: _s(j['status']),
        stockController: _s(j['stockController']),
        headBy: _sn(j['headApprovedBy']),
        headComments: _sn(j['headApprovalComments']),
        headDate: _dt(j['headApprovalDate']),
        omBy: _sn(j['operationsManagerApprovedBy']),
        omComments: _sn(j['operationsManagerComments']),
        omDate: _dt(j['operationsManagerApprovalDate']),
        lines: _l(j['items'], ReqLine.fromJson),
      );
  final int id;
  final String number;
  final String department;
  final String officer;
  final DateTime? date;
  final String purpose;
  final String status;
  final String stockController;
  final String? headBy;
  final String? headComments;
  final DateTime? headDate;
  final String? omBy;
  final String? omComments;
  final DateTime? omDate;
  final List<ReqLine> lines;

  /// Approved by the Headmaster and the Operations Manager.
  bool get isApproved =>
      const ['READY_FOR_ISSUE', 'PARTIALLY_ISSUED', 'CONVERTED_TO_PURCHASE', 'RESOLVED'].contains(status);

  bool get allVerified => lines.isNotEmpty && lines.every((l) => l.verified);
  bool get hasShortage => lines.any((l) => (l.shortage ?? 0) > 0);
  String get summary {
    final n = lines.map((l) => l.item.name).toList();
    final shown = n.take(2).join(', ');
    return n.length > 2 ? '$shown +${n.length - 2}' : shown;
  }
}

class IssueLine {
  IssueLine(this.requisitionLineId, this.item, this.location, this.qty, this.uom, [this.remarks = '']);
  factory IssueLine.fromJson(Map<String, dynamic> j) => IssueLine(
      _i(_m(j['requisitionLine'])?['id']), Item.fromJson(_m(j['item']) ?? {}),
      _s(_m(j['stockLocation'])?['name']), _d(j['quantityIssued']), _s(j['unitOfMeasure']), _s(j['remarks']));
  final String remarks;
  final int requisitionLineId;
  final Item item;
  final String location;
  final double qty;
  final String uom;
}

class StockIssue {
  StockIssue(this.id, this.number, this.requisitionId, this.issuedBy, this.receivedBy, this.date, this.remarks, this.lines,
      [this.requisitionNumber = '']);
  factory StockIssue.fromJson(Map<String, dynamic> j) => StockIssue(
      _i(j['id']), _s(j['issueNumber']), _i(_m(j['requisition'])?['id']), _s(j['issuedBy']), _s(j['receivedBy']),
      _dt(j['issueDate']), _s(j['remarks']), _l(j['items'], IssueLine.fromJson),
      _s(_m(j['requisition'])?['requisitionNumber']));
  final String requisitionNumber;
  final int id;
  final String number;
  final int requisitionId;
  final String issuedBy;
  final String receivedBy;
  final DateTime? date;
  final String remarks;
  final List<IssueLine> lines;
}

// ---------------------------------------------------------------------------
// Purchase request (BVC-BOP-PROC-003): Stock Controller > Headmaster (restock only)
// > OM > OD1 + OD2 above USD 300 > RA above USD 1,000 or outside budget.
// Every approval is signed; the server decides which signatures are needed.
// ---------------------------------------------------------------------------

/// Backend step code (ApprovalStep) that an app role signs, or null.
String? approvalStepOf(Role r) => switch (r) {
      Role.head => 'HEADMASTER',
      Role.om => 'OPERATIONS_MANAGER',
      Role.od1 => 'OD1',
      Role.od2 => 'OD2',
      Role.ra => 'RA',
      _ => null,
    };

/// Short name for the stepper.
String approvalStepLabel(String step) => switch (step) {
      'HEADMASTER' => 'Head',
      'OPERATIONS_MANAGER' => 'OM',
      _ => step,
    };

/// Full name for sentences.
String approvalStepTitle(String step) => switch (step) {
      'HEADMASTER' => 'the Headmaster',
      'OPERATIONS_MANAGER' => 'the Operations Manager',
      'RA' => 'the Responsible Authority',
      _ => step,
    };

/// One signed approval or rejection.
class ApprovalEntry {
  ApprovalEntry(this.step, this.approved, this.by, this.comment, this.at, this.signatureId);
  factory ApprovalEntry.fromJson(Map<String, dynamic> j) {
    final s = _m(j['signature']);
    return ApprovalEntry(_s(j['step']), j['decision'] == 'APPROVED', _s(_m(j['approver'])?['fullName']),
        _sn(j['comment']), _dt(j['decidedAt']), s == null ? null : _i(s['id']));
  }
  final String step;
  final bool approved;
  final String by;
  final String? comment;
  final DateTime? at;
  final int? signatureId;
}

/// Where a purchase request stands in its approval chain (ApprovalProgress).
class Approval {
  const Approval({this.requiredSteps = const [], this.awaiting = const [], this.history = const []});
  factory Approval.fromJson(Map<String, dynamic>? j) => j == null
      ? const Approval()
      : Approval(
          requiredSteps: [for (final s in (j['requiredSteps'] as List? ?? const [])) _s(s)],
          awaiting: [for (final s in (j['awaiting'] as List? ?? const [])) _s(s)],
          history: _l(j['history'], ApprovalEntry.fromJson),
        );
  final List<String> requiredSteps;
  final List<String> awaiting;
  final List<ApprovalEntry> history;

  ApprovalEntry? decisionFor(String step) => history.where((e) => e.step == step).firstOrNull;
}

/// Suggested purchase quantity for an item. Works at zero stock too.
class Recommendation {
  Recommendation(this.itemId, this.quantity, this.unitPrice, this.explanation);
  factory Recommendation.fromJson(Map<String, dynamic> j) => Recommendation(_i(j['itemId']),
      _d(j['recommendedQuantity']), j['estimatedUnitPrice'] == null ? null : _d(j['estimatedUnitPrice']), _s(j['explanation']));
  final int itemId;
  final double quantity;

  /// Price on the last order for the item, if it was ever ordered.
  final double? unitPrice;
  final String explanation;
}

class PrLine {
  PrLine(this.id, this.item, this.quantity, this.uom, this.unitPrice, this.total, this.remarks, [this.recommended]);
  factory PrLine.fromJson(Map<String, dynamic> j) => PrLine(_i(j['id']), Item.fromJson(_m(j['item']) ?? {}),
      _d(j['quantity']), _s(j['unitOfMeasure']), _d(j['estimatedUnitPrice']), _d(j['estimatedLineTotal']), _s(j['remarks']),
      j['recommendedQuantity'] == null ? null : _d(j['recommendedQuantity']));
  final int id;
  final double? recommended;
  final Item item;
  final double quantity;
  final String uom;
  final double unitPrice;
  final double total;
  final String remarks;
}

class PurchaseRequest {
  PurchaseRequest({
    required this.id,
    required this.number,
    required this.requisitionId,
    required this.requisitionNumber,
    required this.date,
    required this.requestedBy,
    required this.department,
    required this.justification,
    required this.status,
    required this.total,
    required this.omBy,
    required this.omComments,
    required this.omDate,
    required this.od1By,
    required this.od1Comments,
    required this.od1Date,
    required this.od1RejBy,
    required this.od1RejComments,
    required this.od2By,
    required this.od2Comments,
    required this.od2Date,
    required this.od2RejBy,
    required this.od2RejComments,
    required this.raBy,
    required this.raComments,
    required this.raDate,
    required this.raRejBy,
    required this.raRejComments,
    required this.lines,
    this.raisedBy = '',
    this.requiredBy,
    this.rejectionReason,
    this.approval = const Approval(),
    this.budgetLine = '',
    this.budgetBalance,
    this.outsideBudget = false,
    this.bucket = '',
    this.ledgerLine = '',
  });
  factory PurchaseRequest.fromJson(Map<String, dynamic> j) {
    final r = _m(j['requisition']);
    return PurchaseRequest(
      id: _i(j['id']),
      number: _s(j['requestNumber']),
      requisitionId: _i(r?['id'] ?? j['requisitionId']),
      requisitionNumber: _s(r?['requisitionNumber'] ?? j['requisitionNumber']),
      date: _dt(j['requestDate']),
      requestedBy: _s(j['requestedBy']),
      department: _s(j['requestingDepartment']),
      justification: _s(j['justification']),
      status: _s(j['status']),
      total: _d(j['estimatedTotal']),
      omBy: _sn(j['operationsManager']),
      omComments: _sn(j['omComments']),
      omDate: _dt(j['omReviewDate']),
      od1By: _sn(j['od1ApprovedBy']),
      od1Comments: _sn(j['od1Comments']),
      od1Date: _dt(j['od1ApprovalDate']),
      od1RejBy: _sn(j['od1RejectedBy']),
      od1RejComments: _sn(j['od1RejectionComments']),
      od2By: _sn(j['od2ApprovedBy']),
      od2Comments: _sn(j['od2Comments']),
      od2Date: _dt(j['od2ApprovalDate']),
      od2RejBy: _sn(j['od2RejectedBy']),
      od2RejComments: _sn(j['od2RejectionComments']),
      raBy: _sn(j['responsibleAuthority']),
      raComments: _sn(j['raComments']),
      raDate: _dt(j['raApprovalDate']),
      raRejBy: _sn(j['raRejectedBy']),
      raRejComments: _sn(j['raRejectionComments']),
      lines: _l(j['items'], PrLine.fromJson),
      raisedBy: _s(_m(j['raisedBy'])?['username']),
      requiredBy: _dt(j['requiredBy']),
      rejectionReason: _sn(j['rejectionReason']),
      approval: Approval.fromJson(_m(j['approval'])),
      budgetLine: _s(j['budgetLine']),
      budgetBalance: j['budgetBalance'] == null ? null : _d(j['budgetBalance']),
      outsideBudget: j['outsideBudget'] == true,
      bucket: _s(j['bucket']),
      ledgerLine: _s(j['ledgerLine']),
    );
  }
  final String budgetLine;
  final double? budgetBalance; // left on the budget line when the request was raised
  final bool outsideBudget;
  final String bucket, ledgerLine; // fee income type that funds it
  final int id;
  final String number;
  final int requisitionId;
  final String requisitionNumber;
  final DateTime? date;
  final String requestedBy;
  final String department;
  final String justification;
  final String status;
  final double total;
  final String? omBy, omComments, od1By, od1Comments, od1RejBy, od1RejComments;
  final String? od2By, od2Comments, od2RejBy, od2RejComments, raBy, raComments, raRejBy, raRejComments;
  final DateTime? omDate, od1Date, od2Date, raDate;
  final List<PrLine> lines;

  /// Login name of the Stock Controller who raised it (empty on old requests).
  final String raisedBy;
  final DateTime? requiredBy;
  final String? rejectionReason;
  final Approval approval;

  /// Signatures this request needs, in order.
  List<String> get chain => approval.requiredSteps.isNotEmpty
      ? approval.requiredSteps
      : ['OPERATIONS_MANAGER', if (total > 300) ...['OD1', 'OD2'], if (total > 1000) 'RA'];

  /// Written quotations needed before an order (BVC-BOP-PROC-003 s.3.4).
  int get quotationsNeeded => total >= 500 ? 3 : 1;

  bool get needsRa => chain.contains('RA');
  bool get isApproved => status == 'APPROVED' || status == 'CONVERTED_TO_PO';
  bool get isPending => approval.awaiting.isNotEmpty;

  /// Closed without buying anything, so a new request may be raised.
  bool get isClosed => status == 'REJECTED' || status == 'CANCELLED';
  String get summary {
    final n = lines.map((l) => l.item.name).toList();
    final shown = n.take(2).join(', ');
    return n.length > 2 ? '$shown +${n.length - 2}' : shown;
  }
}

// ---------------------------------------------------------------------------
// Purchase order
// ---------------------------------------------------------------------------
class PoLine {
  PoLine(this.id, this.prLineId, this.item, this.quantity, this.uom, this.unitPrice, this.total);
  factory PoLine.fromJson(Map<String, dynamic> j) => PoLine(_i(j['id']), _i(_m(j['purchaseRequestLine'])?['id']),
      Item.fromJson(_m(j['item']) ?? {}), _d(j['quantity']), _s(j['unitOfMeasure']), _d(j['unitPrice']), _d(j['lineTotal']));
  final int id;
  final int prLineId;
  final Item item;
  final double quantity;
  final String uom;
  final double unitPrice;
  final double total;
}

class PurchaseOrder {
  PurchaseOrder({
    required this.id,
    required this.number,
    required this.prId,
    required this.prNumber,
    required this.supplier,
    required this.contact,
    required this.orderDate,
    required this.expected,
    required this.deliveryLocation,
    required this.terms,
    required this.remarks,
    required this.subTotal,
    required this.tax,
    required this.total,
    required this.status,
    required this.preparedBy,
    required this.issuedBy,
    required this.lines,
    this.budgetLine = '',
    this.bucket = '',
    this.ledgerLine = '',
  });

  /// From the purchase request, to classify the payment voucher.
  final String budgetLine, bucket, ledgerLine;
  factory PurchaseOrder.fromJson(Map<String, dynamic> j) {
    final p = _m(j['purchaseRequest']);
    return PurchaseOrder(
      id: _i(j['id']),
      number: _s(j['orderNumber']),
      prId: _i(p?['id']),
      prNumber: _s(p?['requestNumber']),
      budgetLine: _s(p?['budgetLine']),
      bucket: _s(p?['bucket']),
      ledgerLine: _s(p?['ledgerLine']),
      supplier: _s(j['supplierName']),
      contact: _s(j['supplierContact']),
      orderDate: _dt(j['orderDate']),
      expected: _dt(j['expectedDeliveryDate']),
      deliveryLocation: _s(j['deliveryLocation']),
      terms: _s(j['paymentTerms']),
      remarks: _s(j['remarks']),
      subTotal: _d(j['subTotal']),
      tax: _d(j['taxAmount']),
      total: _d(j['totalAmount']),
      status: _s(j['status']),
      preparedBy: _s(j['preparedBy']),
      issuedBy: _s(j['issuedBy']),
      lines: _l(j['items'], PoLine.fromJson),
    );
  }
  final int id;
  final String number;
  final int prId;
  final String prNumber;
  final String supplier;
  final String contact;
  final DateTime? orderDate;
  final DateTime? expected;
  final String deliveryLocation;
  final String terms;
  final String remarks;
  final double subTotal;
  final double tax;
  final double total;
  final String status;
  final String preparedBy;
  final String issuedBy;
  final List<PoLine> lines;
}

// ---------------------------------------------------------------------------
// Goods Received Voucher: Create > Submit > Stock Controller verifies > requester signs > OM approves (adds stock)
// ---------------------------------------------------------------------------
class GrvLine {
  GrvLine({
    required this.id,
    required this.poLineId,
    required this.item,
    required this.location,
    required this.ordered,
    required this.previous,
    required this.delivered,
    required this.accepted,
    required this.rejected,
    required this.damaged,
    required this.outstanding,
    required this.uom,
    required this.remarks,
  });
  factory GrvLine.fromJson(Map<String, dynamic> j) => GrvLine(
        id: _i(j['id']),
        poLineId: _i(_m(j['purchaseOrderLine'])?['id']),
        item: Item.fromJson(_m(j['item']) ?? {}),
        location: _s(_m(j['stockLocation'])?['name']),
        ordered: _d(j['quantityOrdered']),
        previous: _d(j['quantityPreviouslyReceived']),
        delivered: _d(j['quantityDelivered']),
        accepted: _d(j['quantityAccepted']),
        rejected: _d(j['quantityRejected']),
        damaged: _d(j['quantityDamaged']),
        outstanding: _d(j['quantityOutstanding']),
        uom: _s(j['unitOfMeasure']),
        remarks: _s(j['inspectionRemarks']),
      );
  final int id;
  final int poLineId;
  final Item item;
  final String location;
  final double ordered, previous, delivered, accepted, rejected, damaged, outstanding;
  final String uom;
  final String remarks;
}

class Grv {
  Grv({
    required this.id,
    required this.number,
    required this.poId,
    required this.poNumber,
    required this.supplier,
    required this.deliveryNote,
    required this.deliveryDate,
    required this.createdBy,
    required this.receivedBy,
    required this.vehicle,
    required this.driver,
    required this.submittedBy,
    required this.verifiedBy,
    required this.verifyRemarks,
    required this.requester,
    required this.requesterSignedBy,
    required this.requesterSignedAt,
    required this.requesterRemarks,
    required this.requesterSignatureId,
    required this.approvedBy,
    required this.approvalComments,
    required this.rejectedBy,
    required this.rejectionReason,
    required this.remarks,
    required this.status,
    required this.date,
    required this.lines,
  });
  factory Grv.fromJson(Map<String, dynamic> j) {
    final p = _m(j['purchaseOrder']);
    return Grv(
      id: _i(j['id']),
      number: _s(j['grvNumber']),
      poId: _i(p?['id']),
      poNumber: _s(p?['orderNumber']),
      supplier: _s(j['supplierName'] ?? p?['supplierName']),
      deliveryNote: _s(j['deliveryNoteNumber']),
      deliveryDate: _dt(j['deliveryDate']),
      createdBy: _s(j['createdBy']),
      receivedBy: _s(j['receivedBy']),
      vehicle: _s(j['vehicleRegistration']),
      driver: _s(j['driverName']),
      submittedBy: _sn(j['submittedBy']),
      verifiedBy: _sn(j['verifiedBy']),
      verifyRemarks: _sn(j['verificationRemarks']),
      requester: _sn(j['requester']),
      requesterSignedBy: _sn(j['requesterSignedBy']),
      requesterSignedAt: _dt(j['requesterSignedAt']),
      requesterRemarks: _sn(j['requesterRemarks']),
      requesterSignatureId: j['requesterSignatureId'] == null ? null : _i(j['requesterSignatureId']),
      approvedBy: _sn(j['approvedBy']),
      approvalComments: _sn(j['approvalComments']),
      rejectedBy: _sn(j['rejectedBy']),
      rejectionReason: _sn(j['rejectionReason']),
      remarks: _s(j['remarks']),
      status: _s(j['status']),
      date: _dt(j['receivedDate']),
      lines: _l(j['items'], GrvLine.fromJson),
    );
  }
  final int id;
  final String number;
  final int poId;
  final String poNumber;
  final String supplier;
  final String deliveryNote;
  final DateTime? deliveryDate;
  final String createdBy, receivedBy, vehicle, driver;
  final String? submittedBy, verifiedBy, verifyRemarks, approvedBy, approvalComments, rejectedBy, rejectionReason;

  /// Login name of whoever raised the requisition; null for a restock.
  final String? requester;
  final String? requesterSignedBy, requesterRemarks;
  final DateTime? requesterSignedAt;
  final int? requesterSignatureId;
  final String remarks;
  final String status;
  final DateTime? date;
  final List<GrvLine> lines;
  bool get stockAdded => status == 'FULLY_ACCEPTED' || status == 'PARTIALLY_ACCEPTED';
  bool get awaitingRequester => status == 'PENDING_REQUESTER_SIGNATURE';
}

// ---------------------------------------------------------------------------
// Quotations, three-way match, payment vouchers and HP4
// ---------------------------------------------------------------------------
class Quotation {
  Quotation(this.id, this.supplier, this.contact, this.amount, this.reference, this.notes, this.by);
  factory Quotation.fromJson(Map<String, dynamic> j) => Quotation(_i(j['id']), _s(j['supplierName']),
      _s(j['supplierContact']), _d(j['amount']), _s(j['reference']), _s(j['notes']), _s(_m(j['recordedBy'])?['fullName']));
  final int id;
  final String supplier;
  final String contact;
  final double amount;
  final String reference;
  final String notes;
  final String by;
}

class MatchLine {
  MatchLine(this.item, this.uom, this.ordered, this.accepted, this.unitPrice);
  factory MatchLine.fromJson(Map<String, dynamic> j) => MatchLine(
      _s(j['itemName']), _s(j['unitOfMeasure']), _d(j['ordered']), _d(j['accepted']), _d(j['unitPrice']));
  final String item;
  final String uom;
  final double ordered;
  final double accepted;
  final double unitPrice;
}

/// Purchase order against goods received (ThreeWayMatch). The invoice matches
/// when it is not more than [payable].
class ThreeWayMatch {
  ThreeWayMatch(this.supplier, this.orderTotal, this.received, this.vouchered, this.payable, this.lines);
  factory ThreeWayMatch.fromJson(Map<String, dynamic> j) => ThreeWayMatch(_s(j['supplierName']), _d(j['orderTotal']),
      _d(j['receivedValue']), _d(j['alreadyVouchered']), _d(j['payable']), _l(j['lines'], MatchLine.fromJson));
  final String supplier;
  final double orderTotal;
  final double received;
  final double vouchered;
  final double payable;
  final List<MatchLine> lines;
}

const kBuckets = {
  'FEES': 'Fees',
  'UNIFORMS_AND_REGALIA': 'Uniforms & Regalia',
  'TRANSPORT': 'Transport',
};
const kLedgerLines = {
  'TUITION': 'Tuition',
  'BOARDING': 'Boarding',
  'LEVIES': 'Levies',
  'MEALS': 'Meals',
  'OTHER': 'Other',
};
const kPaymentMethods = {
  'CASH': 'Cash',
  'BANK_TRANSFER': 'Bank transfer',
  'CHEQUE': 'Cheque',
  'MOBILE_MONEY': 'Mobile money',
  'CARD': 'Card',
};

/// "Fees: Boarding" or "Transport"
String fundingLabel(String bucket, String ledgerLine) {
  final b = kBuckets[bucket] ?? bucket;
  return ledgerLine.isEmpty ? b : '$b: ${kLedgerLines[ledgerLine] ?? ledgerLine}';
}

class PaymentVoucher {
  PaymentVoucher({
    required this.id,
    required this.number,
    required this.poId,
    required this.poNumber,
    required this.payee,
    required this.description,
    required this.invoiceNumber,
    required this.invoiceDate,
    required this.amount,
    required this.orderTotal,
    required this.received,
    required this.vouchered,
    required this.bucket,
    required this.ledgerLine,
    required this.expenditure,
    required this.budgetLine,
    required this.status,
    required this.raisedBy,
    required this.raisedByName,
    required this.raisedAt,
    required this.rejectionReason,
    required this.cancellationReason,
    required this.method,
    required this.reference,
    required this.paidAt,
    required this.paidBy,
    required this.payeeSigner,
    required this.payeeSignatureId,
    required this.approval,
  });
  factory PaymentVoucher.fromJson(Map<String, dynamic> j) {
    final sig = _m(j['payeeSignature']);
    return PaymentVoucher(
      id: _i(j['id']),
      number: _s(j['voucherNumber']),
      poId: _i(j['purchaseOrderId']),
      poNumber: _s(j['orderNumber']),
      payee: _s(j['payee']),
      description: _s(j['description']),
      invoiceNumber: _s(j['invoiceNumber']),
      invoiceDate: _dt(j['invoiceDate']),
      amount: _d(j['amount']),
      orderTotal: _d(j['orderTotal']),
      received: _d(j['receivedValue']),
      vouchered: _d(j['alreadyVouchered']),
      bucket: _s(j['bucket']),
      ledgerLine: _s(j['ledgerLine']),
      expenditure: _s(j['expenditureType']),
      budgetLine: _s(j['budgetLine']),
      status: _s(j['status']),
      raisedBy: _s(_m(j['raisedBy'])?['username']),
      raisedByName: _s(_m(j['raisedBy'])?['fullName']),
      raisedAt: _dt(j['raisedAt']),
      rejectionReason: _sn(j['rejectionReason']),
      cancellationReason: _sn(j['cancellationReason']),
      method: _s(j['paymentMethod']),
      reference: _s(j['paymentReference']),
      paidAt: _dt(j['paidAt']),
      paidBy: _s(_m(j['paidBy'])?['fullName']),
      payeeSigner: _s(sig?['signerName']),
      payeeSignatureId: sig == null ? null : _i(sig['id']),
      approval: Approval.fromJson(_m(j['approval'])),
    );
  }
  final int id;
  final String number;
  final int poId;
  final String poNumber;
  final String payee, description, invoiceNumber;
  final DateTime? invoiceDate;
  final double amount, orderTotal, received, vouchered;
  final String bucket, ledgerLine, expenditure, budgetLine, status;
  final String raisedBy; // login name
  final String raisedByName;
  final DateTime? raisedAt;
  final String? rejectionReason, cancellationReason;
  final String method, reference, paidBy, payeeSigner;
  final DateTime? paidAt;
  final int? payeeSignatureId;
  final Approval approval;

  String get funding => fundingLabel(bucket, ledgerLine);
  bool get isClosed => status == 'REJECTED' || status == 'CANCELLED';
}

class Hp4Entry {
  Hp4Entry(this.id, this.bucket, this.type, this.amount, this.balanceAfter, this.voucherId, this.voucherNumber,
      this.ledgerLine, this.reference, this.description, this.by, this.at);
  factory Hp4Entry.fromJson(Map<String, dynamic> j) => Hp4Entry(
      _i(j['id']), _s(j['bucket']), _s(j['type']), _d(j['amount']), _d(j['balanceAfter']), _i(j['voucherId']),
      _s(j['voucherNumber']), _s(j['ledgerLine']), _s(j['reference']), _s(j['description']),
      _s(_m(j['postedBy'])?['fullName']), _dt(j['postedAt']));
  final int id;
  final String bucket;
  final String type;
  final double amount;
  final double balanceAfter;
  final int voucherId;
  final String voucherNumber;
  final String ledgerLine;
  final String reference;
  final String description;
  final String by;
  final DateTime? at;
}
