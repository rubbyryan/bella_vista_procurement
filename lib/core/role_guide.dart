import 'models.dart';
import 'user_store.dart';

/// What each role is for and what it can and cannot do (correction 3). Read-only: the rules
/// themselves are enforced by the server, so this text must be kept in step with it.
class RoleGuide {
  const RoleGuide({
    required this.appRole,
    required this.title,
    required this.job,
    required this.can,
    required this.cannot,
    this.code,
  });

  final Role appRole;
  final String title;
  final String job;
  final List<String> can;
  final List<String> cannot;

  /// Set when one account role has rights beyond the screen set it shares (the FRO).
  final String? code;

  /// Account roles (as chosen on the Users page) that get this set of screens and rights.
  List<BackendRole> get accountRoles => kBackendRoles
      .where((r) => code != null ? r.code == code : r.appRole == appRole && !kRoleGuides.any((g) => g.code == r.code))
      .toList();
}

const kRoleGuides = <RoleGuide>[
  RoleGuide(
    appRole: Role.requester,
    code: 'FRO',
    title: 'Finance & Registry Officer (FRO)',
    job: 'Keeps the student records, invoices students and receipts what they pay.',
    can: [
      'Register students and update their details',
      'Charge one student, or a whole class, from the price list',
      'Invoice uniforms by item and size at the listed price',
      'Receipt payments, one fee income type per receipt, and give change from the change imprest (FRM-76)',
      'See the students allowed to eat each day (FRM-23)',
      'Everything a Requester can do',
    ],
    cannot: [
      'Set or change prices',
      'Cancel an invoice or reverse a receipt (the OM does)',
      'Hand over uniforms (Stores does, once paid)',
      'Restore the change imprest alone (the OM confirms it)',
    ],
  ),
  RoleGuide(
    appRole: Role.requester,
    title: 'Requester',
    job: 'Asks Stores for the items their department needs, and confirms when they arrive.',
    can: [
      'Raise requisitions for their own department, with a budget line, purpose and priority (Normal, High or Urgent with a reason)',
      'See the requisitions of their own department',
      'Sign for goods delivered against their requisition',
      'Receive a purchase cash advance, then return receipts and change within 2 working days',
      'Sign for goods bought with their advance',
      'Look up items and categories in the catalogue',
    ],
    cannot: [
      'Request for another department or see its requisitions',
      'Approve anything',
      'Raise purchase requests, record quotations or create orders',
      'Record deliveries, raise or pay vouchers',
      'Add items or change stock levels',
    ],
  ),
  RoleGuide(
    appRole: Role.stores,
    title: 'Stock Controller (Stores)',
    job: 'Runs the stores: checks stock, issues items and raises purchase requests for what is short.',
    can: [
      'Check stock on a requisition and recommend at least the quantity requested',
      'Issue items once the Headmaster and OM have approved, on a signed issue note (FRM-51)',
      'Raise purchase requests for a shortfall, or to restock from Purchases',
      'Record quotations and attach scanned copies (FRM-52)',
      'Verify deliveries recorded by Security',
      'Record goods bought with a cash advance',
      'Manage items, stock levels, categories, locations and departments',
      'Receive, transfer and adjust stock; see the usage report',
      'Hand over uniforms against a fully paid invoice, on a signed issue note (FRM-51)',
    ],
    cannot: [
      'Approve requisitions or purchase requests',
      'Create or issue purchase orders',
      'Approve deliveries into stock',
      'Raise, authorise or pay payment vouchers',
      'Use petty cash',
    ],
  ),
  RoleGuide(
    appRole: Role.head,
    title: 'Headmaster',
    job: 'First approver: every requisition and every purchase request starts with the Headmaster.',
    can: [
      'Approve or reject requisitions (before the OM); a rejection needs a comment',
      'Sign every purchase request first, whatever the amount',
      'View purchases, payments, deliveries, stock and petty cash',
    ],
    cannot: [
      'Create orders, record deliveries or issue stock',
      'Raise, authorise or pay payment vouchers',
      'Change the catalogue',
    ],
  ),
  RoleGuide(
    appRole: Role.om,
    title: 'Operations Manager (OM)',
    job: 'Approves after the Headmaster, runs purchasing and keeps the petty cash box.',
    can: [
      'Approve or reject requisitions after the Headmaster',
      'Sign purchase requests after the Headmaster',
      'Record quotations; create and issue purchase orders (FRM-49), or order without a quotation below USD 500',
      'Approve deliveries, which adds the stock, or reject them',
      'Authorise payment vouchers (alone up to USD 300)',
      'Give purchase cash advances against an approved purchase request',
      'Set student prices, cancel unpaid student invoices and reverse wrong receipts, with a reason',
      'Confirm the daily restoring of the change imprest',
      'Petty cash: request the USD 400 imprest, pay out, hand out cash, take receipts back, request top-ups',
      'See the management summary and the audit trail',
    ],
    cannot: [
      'Approve before the Headmaster has',
      'Raise or pay payment vouchers',
      'Approve their own petty cash requests (OD1 and OD2 do)',
    ],
  ),
  RoleGuide(
    appRole: Role.od1,
    title: 'Operations Director 1 (OD1)',
    job: 'Second signature on larger purchases and payments, and on petty cash.',
    can: [
      'Sign purchase requests and payment vouchers above USD 300, after the OM (OD1 and OD2 in either order)',
      'Approve the petty cash imprest and top-ups',
      'View purchases, payments, deliveries and stock',
    ],
    cannot: ['Raise requests, create orders, record deliveries or pay'],
  ),
  RoleGuide(
    appRole: Role.od2,
    title: 'Operations Director 2 (OD2)',
    job: 'Second signature on larger purchases and payments, and on petty cash.',
    can: [
      'Sign purchase requests and payment vouchers above USD 300, after the OM (OD1 and OD2 in either order)',
      'Approve the petty cash imprest and top-ups',
      'View purchases, payments, deliveries and stock',
    ],
    cannot: ['Raise requests, create orders, record deliveries or pay'],
  ),
  RoleGuide(
    appRole: Role.ra,
    title: 'Responsible Authority (RA)',
    job: 'Final signature on the largest purchases and anything outside budget.',
    can: [
      'Sign purchase requests and payment vouchers above USD 1,000 or outside budget, last, after OD1 and OD2',
      'View purchases, payments, deliveries and stock',
    ],
    cannot: ['Sign before OD1 and OD2', 'Raise requests, create orders, record deliveries or pay'],
  ),
  RoleGuide(
    appRole: Role.hoa,
    title: 'Head Office Administrator (HOA)',
    job: 'Pays suppliers and advances from HP4 and keeps the payment records.',
    can: [
      'Raise payment vouchers (FRM-07) after a delivery is approved, for no more than the goods received',
      'Pay authorised vouchers from HP4, with the payee signing; the voucher is stamped PAID',
      'Post money received into the HP4 fee income buckets',
      'Get told what students have paid, and post it to HP4 when the money arrives',
      'Set student prices; see student accounts and money received per fee income type',
      'Raise and pay vouchers for advances and petty cash; acquit advances',
      'See the management summary and the audit trail',
    ],
    cannot: [
      'Approve requisitions or purchase requests',
      'Record quotations or create orders',
      'Pay a supplier before the delivery is approved, or the same invoice twice',
      'Change stock or the catalogue',
    ],
  ),
  RoleGuide(
    appRole: Role.security,
    title: 'Security Officer',
    job: 'Records what arrives at the gate against an issued purchase order.',
    can: [
      'Find the order by order, purchase request or requisition number',
      'Record a delivery (FRM-50): what came, what is accepted and why anything is refused',
    ],
    cannot: ['Raise requisitions', 'See purchasing or payments', 'Add anything to stock'],
  ),
  RoleGuide(
    appRole: Role.admin,
    title: 'System Administrator',
    job: 'Looks after accounts and settings. Takes no part in buying or paying.',
    can: [
      'Create, edit and deactivate users, with job title, phone, department and a strong password',
      'Keep the list of public holidays',
      'See and sign out signed-in devices (3 per account)',
      'See the audit trail and the management summary',
      'Correct items, stock levels, categories, departments and locations (same rights as Stores)',
    ],
    cannot: [
      'Approve, order, receive deliveries, issue or pay (kept apart from the money on purpose)',
      'Let their own password go unchanged: administrator passwords expire every 60 days',
    ],
  ),
];

RoleGuide? guideForAppRole(Role r) {
  for (final g in kRoleGuides) {
    if (g.appRole == r && g.code == null) return g;
  }
  return null;
}

/// The guide for an account role code such as CHEF or HOA.
RoleGuide? guideForCode(String code) {
  for (final g in kRoleGuides) {
    if (g.code == code) return g;
  }
  return guideForAppRole(appRoleFor(code));
}

/// Rules that apply to everyone.
const kRulesForEveryone = [
  'Approvals and receipts are signed by drawing your signature; the system records who signed and when.',
  'An account can be signed in on at most 3 devices at a time.',
  'Every change is recorded in the audit trail with your name.',
  'You are told in Notifications when a document needs you.',
];
