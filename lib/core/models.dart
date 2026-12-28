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

/// The petty cash imprest: its custodian (OM), the HOA and the approvers.
bool canSeePettyCash(Role r) =>
    r == Role.om || r == Role.hoa || r == Role.od1 || r == Role.od2 || r == Role.ra || r == Role.head;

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
    this.maxLevel = 0,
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
      maxLevel: j['maximumStockLevel'] == null ? 0 : _d(j['maximumStockLevel']),
      description: _s(j['description']),
      categoryId: _i(j['categoryId'] ?? c?['id']),
      active: j['active'] is bool ? j['active'] as bool : true,
    );
  }
  final String description;
  final int categoryId;
  final bool active;
  final double maxLevel;
  /// Minimum, reorder and maximum all set above 0, in order (correction of 17 December).
  bool get levelsSet => minLevel > 0 && reorderLevel >= minLevel && maxLevel >= reorderLevel;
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
    case 'CONVERTED_TO_ADVANCE':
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
    case 'ACQUITTED':
    case 'FUNDED':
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
    'CONVERTED_TO_ADVANCE': 'Cash purchase',
    'AWAITING_PAYMENT': 'Awaiting payment',
    'ISSUED': 'Issued',
    'OPEN': 'Awaiting receipt',
    'PARTIALLY_PAID': 'Part paid',
    'PENDING_OD_APPROVAL': 'Pending OD1 / OD2',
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
    final capped = total < quantity ? total : quantity;
    final rec = recommended ?? 0;
    return rec > capped ? rec : capped; // may exceed the requested quantity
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
    this.restock = false,
    this.priority = 'NORMAL',
    this.priorityReason = '',
  });
  final String budgetLine;
  /// NORMAL, HIGH or URGENT. Priority only orders the work; every approval still applies.
  final String priority;
  final String priorityReason;
  bool get urgent => priority == 'URGENT';
  bool get high => priority == 'HIGH';
  /// A Stores restock requisition, made with a restock purchase request: nothing to issue.
  final bool restock;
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
        restock: j['restock'] == true,
        priority: _s(j['priority']).isEmpty ? 'NORMAL' : _s(j['priority']),
        priorityReason: _s(j['priorityReason']),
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
      [this.requisitionNumber = '', this.storesSignatureId, this.recipientSignatureId, this.witnessName = '',
      this.witnessSignatureId]);
  factory StockIssue.fromJson(Map<String, dynamic> j) => StockIssue(
      _i(j['id']), _s(j['issueNumber']), _i(_m(j['requisition'])?['id']), _s(j['issuedBy']), _s(j['receivedBy']),
      _dt(j['issueDate']), _s(j['remarks']), _l(j['items'], IssueLine.fromJson),
      _s(_m(j['requisition'])?['requisitionNumber']),
      j['storesSignatureId'] == null ? null : _i(j['storesSignatureId']),
      j['recipientSignatureId'] == null ? null : _i(j['recipientSignatureId']),
      _s(j['witnessName']),
      j['witnessSignatureId'] == null ? null : _i(j['witnessSignatureId']));
  final String requisitionNumber;
  /// Issue note FRM-51 signatures; null on issues from before signed issue notes.
  final int? storesSignatureId, recipientSignatureId, witnessSignatureId;
  final String witnessName;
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
// Purchase request (BVC-BOP-PROC-003): Stock Controller > Headmaster (every request, s.7)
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
    this.priority = 'NORMAL',
  });
  /// The requisition's priority (NORMAL, HIGH or URGENT).
  final String priority;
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
      priority: _s(j['priority']).isEmpty ? 'NORMAL' : _s(j['priority']),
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
  /// PROC-003 s.3.4: three written quotations at USD 500 and over; below that none are required
  /// (KIT-017 s.3.5: the invoice or receipt and the GRV are the documents).
  int get quotationsNeeded => total >= 500 ? 3 : 0;

  bool get needsRa => chain.contains('RA');
  bool get isApproved => status == 'APPROVED' || status == 'CONVERTED_TO_PO' || status == 'CONVERTED_TO_ADVANCE';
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
    this.reqNumber = '',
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
      reqNumber: _s(j['requisitionNumber'] ?? p?['requisitionNumber']),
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
  /// The requisition the purchase request came from; empty for a restock.
  final String reqNumber;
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
    this.prNumber = '',
    this.reqNumber = '',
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
      prNumber: _s(j['purchaseRequestNumber']),
      reqNumber: _s(j['requisitionNumber']),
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
  /// Purchase request and requisition behind the order (requisition empty for a restock).
  final String prNumber, reqNumber;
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
  Quotation(this.id, this.supplier, this.contact, this.amount, this.reference, this.notes, this.by,
      [this.fileName = '', this.fileType = '', this.fileSize = 0]);
  factory Quotation.fromJson(Map<String, dynamic> j) {
    final a = _m(j['attachment']);
    return Quotation(_i(j['id']), _s(j['supplierName']), _s(j['supplierContact']), _d(j['amount']), _s(j['reference']),
        _s(j['notes']), _s(_m(j['recordedBy'])?['fullName']),
        _s(a?['fileName']), _s(a?['contentType']), a == null ? 0 : _i(a['sizeBytes']));
  }
  /// The written quotation (PDF or photo); empty when none is attached.
  final String fileName, fileType;
  final int fileSize;
  bool get hasFile => fileName.isNotEmpty;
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
    this.purpose = 'SUPPLIER_INVOICE',
    this.advanceId,
    this.pettyCashRequestId,
    this.prNumber = '',
    this.reqNumber = '',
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
      purpose: j['purpose'] == null ? 'SUPPLIER_INVOICE' : _s(j['purpose']),
      advanceId: j['advanceId'] == null ? null : _i(j['advanceId']),
      pettyCashRequestId: j['pettyCashRequestId'] == null ? null : _i(j['pettyCashRequestId']),
      prNumber: _s(j['purchaseRequestNumber']),
      reqNumber: _s(j['requisitionNumber']),
    );
  }
  final int id;
  final String number;
  final int poId; // 0 for an advance or petty cash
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

  /// SUPPLIER_INVOICE, PURCHASE_ADVANCE or PETTY_CASH.
  final String purpose;
  final int? advanceId, pettyCashRequestId;
  /// Supplier invoices: the purchase request and requisition behind the order.
  final String prNumber, reqNumber;
  bool get isSupplierInvoice => purpose == 'SUPPLIER_INVOICE';
  String get purposeLabel => switch (purpose) {
        'PURCHASE_ADVANCE' => 'Purchase advance',
        'PETTY_CASH' => 'Petty cash',
        _ => 'Supplier invoice',
      };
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


// ---------------------------------------------------------------------------
// Purchase advances and petty cash (BVC-BOP-FIN-028 s.4 and s.6)
// ---------------------------------------------------------------------------

/// Suggested cost categories on a voucher (BVC-BOP-FIN-028 s.3).
const kCostCategories = [
  'Staff costs', 'Food & catering', 'Teaching & learning materials', 'ICT & robotics', 'Repairs & maintenance',
  'Utilities', 'Transport & fuel', 'Security', 'Marketing', 'Administration',
];

class VoucherBrief {
  VoucherBrief(this.id, this.number, this.status, this.amount, this.bucket, this.ledgerLine);
  factory VoucherBrief.fromJson(Map<String, dynamic> j) => VoucherBrief(_i(j['id']), _s(j['voucherNumber']),
      _s(j['status']), _d(j['amount']), _s(j['bucket']), _s(j['ledgerLine']));
  final int id;
  final String number, status;
  final double amount;
  final String bucket, ledgerLine;
  bool get isClosed => status == 'REJECTED' || status == 'CANCELLED';
}

class Holder {
  Holder(this.username, this.name, this.role);
  factory Holder.fromJson(Map<String, dynamic> j) => Holder(_s(j['username']), _s(j['fullName']), _s(j['role']));
  final String username, name, role;
}

class DeptUsage {
  DeptUsage(this.department, this.issued);
  factory DeptUsage.fromJson(Map<String, dynamic> j) => DeptUsage(_s(j['department']), _d(j['issued']));
  final String department;
  final double issued;
}

/// One item in the usage report (GET /reports/usage).
class ItemUsage {
  ItemUsage({
    required this.itemId, required this.code, required this.name, required this.uom, required this.category,
    required this.issued, required this.perMonth, required this.onHand, required this.reorderLevel,
    required this.daysOfCover, required this.needed, required this.toBuy, required this.belowReorder,
    required this.byDepartment,
  });
  factory ItemUsage.fromJson(Map<String, dynamic> j) => ItemUsage(
        itemId: _i(j['itemId']),
        code: _s(j['itemCode']),
        name: _s(j['itemName']),
        uom: _s(j['unitOfMeasure']),
        category: _s(j['category']),
        issued: _d(j['issued']),
        perMonth: _d(j['perMonth']),
        onHand: _d(j['onHand']),
        reorderLevel: _d(j['reorderLevel']),
        daysOfCover: j['daysOfCover'] == null ? null : _i(j['daysOfCover']),
        needed: _d(j['neededForPeriod']),
        toBuy: _d(j['toBuy']),
        belowReorder: j['belowReorder'] == true,
        byDepartment: _l(j['byDepartment'], DeptUsage.fromJson),
      );
  final int itemId;
  final String code, name, uom, category;
  final double issued, perMonth, onHand, reorderLevel, needed, toBuy;
  final int? daysOfCover;
  final bool belowReorder;
  final List<DeptUsage> byDepartment;
}

class UsageReport {
  UsageReport(this.from, this.to, this.days, this.forDays, this.items);
  factory UsageReport.fromJson(Map<String, dynamic> j) => UsageReport(
      _dt(j['from']), _dt(j['to']), _i(j['days']), _i(j['forDays']), _l(j['items'], ItemUsage.fromJson));
  final DateTime? from, to;
  final int days, forDays;
  final List<ItemUsage> items;
}

class Holiday {
  Holiday(this.id, this.date, this.name);
  factory Holiday.fromJson(Map<String, dynamic> j) => Holiday(_i(j['id']), _dt(j['date']) ?? DateTime(2000), _s(j['name']));
  final int id;
  final DateTime date;
  final String name;
}

class AdvanceLine {
  AdvanceLine(this.prLineId, this.itemId, this.itemName, this.uom, this.quantity,
      [this.locationId, this.location = '', this.rejected = 0, this.rejectionReason = '']);
  factory AdvanceLine.fromJson(Map<String, dynamic> j) => AdvanceLine(_i(j['purchaseRequestLineId']), _i(j['itemId']),
      _s(j['itemName']), _s(j['unitOfMeasure']), _d(j['quantity']),
      j['stockLocationId'] == null ? null : _i(j['stockLocationId']), _s(j['stockLocation']),
      j['quantityRejected'] == null ? 0 : _d(j['quantityRejected']), _s(j['rejectionReason']));
  final int prLineId, itemId;
  final String itemName, uom;
  final double quantity, rejected;
  final int? locationId;
  final String location, rejectionReason;
}

class Advance {
  Advance({
    required this.id, required this.number, required this.prId, required this.prNumber, required this.reqNumber,
    required this.holder, required this.holderName, required this.amount, required this.description,
    required this.status, required this.createdBy, required this.createdAt, required this.issuedAt,
    required this.dueBy, required this.overdue, required this.bucket, required this.ledgerLine,
    required this.budgetLine, required this.lines, required this.goodsAt, required this.goodsBy,
    required this.goodsRemarks, required this.goods, required this.receipts, required this.change,
    required this.receiptRefs, required this.acquittedAt, required this.acquittedBy, required this.cancelReason,
    required this.vouchers, this.requester = '', this.requesterSignedBy = '', this.requesterSignedAt,
    this.requesterRemarks = '', this.requesterSignatureId, this.stockAddedAt,
  });
  factory Advance.fromJson(Map<String, dynamic> j) => Advance(
        id: _i(j['id']),
        number: _s(j['advanceNumber']),
        prId: _i(j['purchaseRequestId']),
        prNumber: _s(j['requestNumber']),
        reqNumber: _s(j['requisitionNumber']),
        holder: _s(_m(j['holder'])?['username']),
        holderName: _s(j['holderName']),
        amount: _d(j['amount']),
        description: _s(j['description']),
        status: _s(j['status']),
        createdBy: _s(_m(j['createdBy'])?['fullName']),
        createdAt: _dt(j['createdAt']),
        issuedAt: _dt(j['issuedAt']),
        dueBy: _dt(j['dueBy']),
        overdue: j['overdue'] == true,
        bucket: _s(j['bucket']),
        ledgerLine: _s(j['ledgerLine']),
        budgetLine: _s(j['budgetLine']),
        lines: [for (final x in (j['requestLines'] as List? ?? const [])) AdvanceLine.fromJson(_m(x)!)],
        goodsAt: _dt(j['goodsReceivedAt']),
        goodsBy: _s(j['goodsReceivedBy']),
        goodsRemarks: _s(j['goodsRemarks']),
        goods: [for (final x in (j['goods'] as List? ?? const [])) AdvanceLine.fromJson(_m(x)!)],
        receipts: j['receiptsTotal'] == null ? null : _d(j['receiptsTotal']),
        change: j['changeReturned'] == null ? null : _d(j['changeReturned']),
        receiptRefs: _s(j['receiptReferences']),
        acquittedAt: _dt(j['acquittedAt']),
        acquittedBy: _s(j['acquittedBy']),
        cancelReason: _s(j['cancellationReason']),
        vouchers: [for (final x in (j['vouchers'] as List? ?? const [])) VoucherBrief.fromJson(_m(x)!)],
        requester: _s(j['requester']),
        requesterSignedBy: _s(j['requesterSignedBy']),
        requesterSignedAt: _dt(j['requesterSignedAt']),
        requesterRemarks: _s(j['requesterRemarks']),
        requesterSignatureId:
            _m(j['requesterSignature']) == null ? null : _i(_m(j['requesterSignature'])!['id']),
        stockAddedAt: _dt(j['stockAddedAt']),
      );
  /// Who raised the requisition (login name); empty for a restock, which needs no requester signature.
  final String requester, requesterSignedBy, requesterRemarks;
  final DateTime? requesterSignedAt, stockAddedAt;
  final int? requesterSignatureId;
  bool get needsRequesterSignature => requester.isNotEmpty;
  bool get awaitingRequesterSignature => goodsAt != null && stockAddedAt == null;
  final int id, prId;
  final String number, prNumber, reqNumber, holder, holderName, description, status, createdBy;
  final double amount;
  final DateTime? createdAt, issuedAt, dueBy, goodsAt, acquittedAt;
  final bool overdue;
  final String bucket, ledgerLine, budgetLine, goodsBy, goodsRemarks, receiptRefs, acquittedBy, cancelReason;
  final List<AdvanceLine> lines, goods;
  final double? receipts, change;
  final List<VoucherBrief> vouchers;

  String get funding => fundingLabel(bucket, ledgerLine);
  VoucherBrief? get activeVoucher => vouchers.where((v) => !v.isClosed).firstOrNull;
  bool get isOpen => status == 'AWAITING_PAYMENT' || status == 'ISSUED';
}

class PettySpend {
  PettySpend({
    required this.id, required this.number, required this.spentOn, required this.description, required this.category,
    required this.bucket, required this.ledgerLine, required this.given, required this.spent, required this.change,
    required this.recipient, required this.signatureId, required this.receiptRef, required this.status,
    required this.dueBy, required this.overdue, required this.recordedBy, required this.requestNumber,
  });
  factory PettySpend.fromJson(Map<String, dynamic> j) => PettySpend(
        id: _i(j['id']),
        number: _s(j['spendNumber']),
        spentOn: _dt(j['spentOn']),
        description: _s(j['description']),
        category: _s(j['category']),
        bucket: _s(j['bucket']),
        ledgerLine: _s(j['ledgerLine']),
        given: _d(j['amountGiven']),
        spent: j['amountSpent'] == null ? null : _d(j['amountSpent']),
        change: j['changeReturned'] == null ? null : _d(j['changeReturned']),
        recipient: _s(j['recipientName']),
        signatureId: _m(j['recipientSignature']) == null ? null : _i(_m(j['recipientSignature'])!['id']),
        receiptRef: _s(j['receiptReference']),
        status: _s(j['status']),
        dueBy: _dt(j['dueBy']),
        overdue: j['overdue'] == true,
        recordedBy: _s(_m(j['recordedBy'])?['fullName']),
        requestNumber: _s(j['requestNumber']),
      );
  final int id;
  final String number, description, category, bucket, ledgerLine, recipient, receiptRef, status, recordedBy, requestNumber;
  final DateTime? spentOn, dueBy;
  final double given;
  final double? spent, change;
  final int? signatureId;
  final bool overdue;
  bool get isOpen => status == 'OPEN';
  String get funding => fundingLabel(bucket, ledgerLine);
}

class PettyBucket {
  PettyBucket(this.bucket, this.ledgerLine, this.amount, this.voucher);
  factory PettyBucket.fromJson(Map<String, dynamic> j) => PettyBucket(_s(j['bucket']), _s(j['ledgerLine']),
      _d(j['amount']), _m(j['voucher']) == null ? null : VoucherBrief.fromJson(_m(j['voucher'])!));
  final String bucket, ledgerLine;
  final double amount;
  final VoucherBrief? voucher;
}

class PettyRequest {
  PettyRequest({
    required this.id, required this.number, required this.type, required this.status, required this.ceiling,
    required this.cashCounted, required this.receipts, required this.variance, required this.explanation,
    required this.amount, required this.requestedBy, required this.requestedAt, required this.od1, required this.od1At,
    required this.od2, required this.od2At, required this.rejectedBy, required this.rejectionReason,
    required this.fundedAt, required this.byBucket, required this.spends, required this.vouchers,
    this.od1Comment = '', this.od1SignatureId, this.od2Comment = '', this.od2SignatureId,
  });
  factory PettyRequest.fromJson(Map<String, dynamic> j) => PettyRequest(
        id: _i(j['id']),
        number: _s(j['requestNumber']),
        type: _s(j['type']),
        status: _s(j['status']),
        ceiling: _d(j['ceiling']),
        cashCounted: j['cashCounted'] == null ? null : _d(j['cashCounted']),
        receipts: j['receiptsTotal'] == null ? null : _d(j['receiptsTotal']),
        variance: j['variance'] == null ? null : _d(j['variance']),
        explanation: _s(j['varianceExplanation']),
        amount: _d(j['amount']),
        requestedBy: _s(_m(j['requestedBy'])?['fullName']),
        requestedAt: _dt(j['requestedAt']),
        od1: _s(j['od1ApprovedBy']),
        od1At: _dt(j['od1ApprovedAt']),
        od2: _s(j['od2ApprovedBy']),
        od2At: _dt(j['od2ApprovedAt']),
        rejectedBy: _s(j['rejectedBy']),
        rejectionReason: _s(j['rejectionReason']),
        fundedAt: _dt(j['fundedAt']),
        byBucket: [for (final x in (j['byBucket'] as List? ?? const [])) PettyBucket.fromJson(_m(x)!)],
        spends: [for (final x in (j['spends'] as List? ?? const [])) PettySpend.fromJson(_m(x)!)],
        vouchers: [for (final x in (j['vouchers'] as List? ?? const [])) VoucherBrief.fromJson(_m(x)!)],
        od1Comment: _s(j['od1Comment']),
        od1SignatureId: _m(j['od1Signature']) == null ? null : _i(_m(j['od1Signature'])!['id']),
        od2Comment: _s(j['od2Comment']),
        od2SignatureId: _m(j['od2Signature']) == null ? null : _i(_m(j['od2Signature'])!['id']),
      );
  final String od1Comment, od2Comment;
  final int? od1SignatureId, od2SignatureId;
  final int id;
  final String number, type, status, explanation, requestedBy, od1, od2, rejectedBy, rejectionReason;
  final double ceiling, amount;
  final double? cashCounted, receipts, variance;
  final DateTime? requestedAt, od1At, od2At, fundedAt;
  final List<PettyBucket> byBucket;
  final List<PettySpend> spends;
  final List<VoucherBrief> vouchers;
  bool get isInitial => type == 'INITIAL';
  String get typeLabel => isInitial ? 'First issue' : 'Weekly top-up';
}

class PettySummary {
  PettySummary(this.ceiling, this.issued, this.cash, this.unclaimed, this.unclaimedCount, this.openCount,
      this.overdueCount, this.openRequest);
  factory PettySummary.fromJson(Map<String, dynamic> j) => PettySummary(
      _d(j['ceiling']), j['issued'] == true, _d(j['cashOnHand']), _d(j['unclaimedTotal']), _i(j['unclaimedCount']),
      _i(j['openCount']), _i(j['overdueCount']),
      _m(j['openRequest']) == null ? null : PettyRequest.fromJson(_m(j['openRequest'])!));
  final double ceiling, cash, unclaimed;
  final bool issued;
  final int unclaimedCount, openCount, overdueCount;
  final PettyRequest? openRequest;
}

// ---------------------------------------------------------------------------
// Notifications, audit trail, signed-in devices, management dashboard
// ---------------------------------------------------------------------------
class AppNotification {
  const AppNotification(this.id, this.title, this.body, this.link, this.createdAt, this.readAt);
  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
        _i(j['id']), _s(j['title']), _s(j['body']), _s(j['link']), _dt(j['createdAt']), _dt(j['readAt']));
  final int id;
  final String title;
  final String body;
  final String link;
  final DateTime? createdAt;
  final DateTime? readAt;
  bool get unread => readAt == null;
}

class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.at,
    required this.username,
    required this.role,
    required this.action,
    required this.resource,
    required this.resourceId,
    required this.method,
    required this.path,
    required this.status,
    required this.ip,
    required this.device,
    required this.detail,
  });
  factory AuditEntry.fromJson(Map<String, dynamic> j) => AuditEntry(
        id: _i(j['id']),
        at: _dt(j['at']),
        username: _s(j['username']),
        role: _s(j['role']),
        action: _s(j['action']),
        resource: _s(j['resource']),
        resourceId: _s(j['resourceId']),
        method: _s(j['method']),
        path: _s(j['path']),
        status: _i(j['status']),
        ip: _s(j['ip']),
        device: _s(j['device']),
        detail: _s(j['detail']),
      );
  final int id;
  final DateTime? at;
  final String username;
  final String role;
  final String action;
  final String resource;
  final String resourceId;
  final String method;
  final String path;
  final int status;
  final String ip;
  final String device;
  final String detail;
  bool get failed => status >= 400;
}

class AuditResults {
  const AuditResults(this.entries, this.page, this.pages, this.total);
  factory AuditResults.fromJson(Map<String, dynamic> j) =>
      AuditResults(_l(j['entries'], AuditEntry.fromJson), _i(j['page']), _i(j['pages']), _i(j['total']));
  final List<AuditEntry> entries;
  final int page;
  final int pages;
  final int total;
}

/// A short name for a browser User-Agent, e.g. "Chrome on Windows".
String deviceName(String agent) {
  final d = agent;
  if (d.trim().isEmpty) return 'Unknown device';
  var browser = 'Browser';
  if (d.contains('Edg/')) {
    browser = 'Edge';
  } else if (d.contains('OPR/') || d.contains('Opera')) {
    browser = 'Opera';
  } else if (d.contains('Chrome/')) {
    browser = 'Chrome';
  } else if (d.contains('Firefox/')) {
    browser = 'Firefox';
  } else if (d.contains('Safari/')) {
    browser = 'Safari';
  } else if (d.toLowerCase().contains('dart')) {
    browser = 'App';
  }
  var os = '';
  if (d.contains('Android')) {
    os = 'Android';
  } else if (d.contains('iPhone') || d.contains('iPad')) {
    os = 'iPhone/iPad';
  } else if (d.contains('Windows')) {
    os = 'Windows';
  } else if (d.contains('Mac OS')) {
    os = 'Mac';
  } else if (d.contains('Linux')) {
    os = 'Linux';
  }
  return os.isEmpty ? browser : '$browser on $os';
}

class DeviceSession {
  const DeviceSession(this.id, this.username, this.device, this.ip, this.createdAt, this.lastSeenAt, this.expiresAt,
      this.current);
  factory DeviceSession.fromJson(Map<String, dynamic> j) => DeviceSession(_i(j['id']), _s(j['username']),
      _s(j['device']), _s(j['ip']), _dt(j['createdAt']), _dt(j['lastSeenAt']), _dt(j['expiresAt']), j['current'] == true);
  final int id;
  final String username;
  final String device;
  final String ip;
  final DateTime? createdAt;
  final DateTime? lastSeenAt;
  final DateTime? expiresAt;
  final bool current;
  String get deviceLabel => deviceName(device);
}

class Compliance {
  const Compliance(this.kind, this.reference, this.detail, this.link, this.rule);
  factory Compliance.fromJson(Map<String, dynamic> j) =>
      Compliance(_s(j['kind']), _s(j['reference']), _s(j['detail']), _s(j['link']), _s(j['rule']));
  final String kind;
  final String reference;
  final String detail;
  final String link;
  final String rule;

  static const labels = {
    'FEWER_THAN_THREE_QUOTATIONS': 'Fewer than three quotations',
    'QUOTATION_FILE_MISSING': 'Quotation copy missing',
    'ADVANCE_OVERDUE': 'Advance not acquitted',
    'PETTY_CASH_OVERDUE': 'Petty cash not acquitted',
    'ISSUE_NOT_SIGNED': 'Issue note not signed',
    'SLOW_APPROVAL': 'Waiting over 5 days',
    'NO_STOCK_LEVELS': 'Item without stock levels',
  };
  String get label => labels[kind] ?? kind;
}

/// GET /reports/management: what moved in the period, what waits now, and BOP exceptions.
class ManagementSummary {
  ManagementSummary(this.j);
  factory ManagementSummary.fromJson(Map<String, dynamic> j) => ManagementSummary(j);
  final Map<String, dynamic> j;

  Map<String, dynamic> _part(String k) => _m(j[k]) ?? const {};
  int n(String part, String key) => _i(_part(part)[key]);
  double v(String part, String key) => _d(_part(part)[key]);
  DateTime? get from => _dt(j['from']);
  DateTime? get to => _dt(j['to']);
  Map<String, int> get exceptionCounts =>
      {for (final e in (_m(j['exceptionCounts']) ?? const <String, dynamic>{}).entries) e.key: _i(e.value)};
  int get exceptionTotal => exceptionCounts.values.fold(0, (a, b) => a + b);
  List<Compliance> get exceptions => _l(j['exceptions'], Compliance.fromJson);
}
