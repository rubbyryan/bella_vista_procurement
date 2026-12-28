import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models.dart';
import 'state.dart';

// ---------------------------------------------------------------------------
// Students and the money they pay (BVC-BOP-FIN-028 s.3.8 and s.5, PROC-003 s.5, KIT-017 s.5)
// ---------------------------------------------------------------------------
double _d(dynamic v) => v is num ? v.toDouble() : (double.tryParse('$v') ?? 0);
double? _dn(dynamic v) => v == null ? null : _d(v);
int _i(dynamic v) => v is num ? v.toInt() : (int.tryParse('$v') ?? 0);
String _s(dynamic v) => v == null ? '' : '$v';
DateTime? _dt(dynamic v) => v is String ? DateTime.tryParse(v) : null;
Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : {};
List<T> _l<T>(dynamic v, T Function(Map<String, dynamic>) f) =>
    v is List ? v.whereType<Map>().map((e) => f(Map<String, dynamic>.from(e))).toList() : <T>[];

const kSections = {'PRIMARY': 'Primary', 'HIGH': 'High School'};
const kResidences = {'DAY_SCHOLAR': 'Day scholar', 'BOARDER': 'Boarder'};

/// Who sees what (same lists as the server). The FRO shares the Requester screens, so the account role is
/// checked as well as the screen set.
bool canSeeStudents(Role r, String roleCode) =>
    roleCode == 'FRO' || r == Role.om || r == Role.hoa || r == Role.head || r == Role.od1 || r == Role.od2 || r == Role.ra;
bool canSeeDiners(Role r, String roleCode) =>
    canSeeStudents(r, roleCode) || r == Role.stores || roleCode == 'CHEF' || roleCode == 'BOARDING_MASTER';
bool canSeeUniforms(Role r) => r == Role.stores;
bool canSetPrices(Role r) => r == Role.om || r == Role.hoa;

class Student {
  Student.fromJson(Map<String, dynamic> j)
      : id = _i(j['id']),
        number = _s(j['studentNumber']),
        firstName = _s(j['firstName']),
        lastName = _s(j['lastName']),
        dateOfBirth = _dt(j['dateOfBirth']),
        section = _s(j['section']),
        className = _s(j['className']),
        residence = _s(j['residence']),
        guardianName = _s(j['guardianName']),
        guardianPhone = _s(j['guardianPhone']),
        guardianEmail = _s(j['guardianEmail']),
        status = _s(j['status']),
        balance = _d(j['balance']);
  final int id;
  final String number, firstName, lastName, section, className, residence;
  final String guardianName, guardianPhone, guardianEmail, status;
  final DateTime? dateOfBirth;
  final double balance;
  String get name => '$firstName $lastName';
  bool get active => status == 'ACTIVE';
}

class FeeType {
  FeeType.fromJson(Map<String, dynamic> j)
      : id = _i(j['id']),
        name = _s(j['name']),
        bucket = _s(j['bucket']),
        ledgerLine = _s(j['ledgerLine']),
        primaryPrice = _dn(j['primaryPrice']),
        highPrice = _dn(j['highPrice']),
        active = j['active'] == true;
  final int id;
  final String name, bucket, ledgerLine;
  final double? primaryPrice, highPrice;
  final bool active;
  bool get isMeals => ledgerLine == 'MEALS';
  double? priceFor(String section) => section == 'PRIMARY' ? primaryPrice : highPrice;

  /// Meals are for day scholars and boarding for boarders.
  bool appliesTo(String residence) => switch (ledgerLine) {
        'MEALS' => residence == 'DAY_SCHOLAR',
        'BOARDING' => residence == 'BOARDER',
        _ => true,
      };
}

class UniformPrice {
  UniformPrice.fromJson(Map<String, dynamic> j)
      : itemId = _i(j['itemId']),
        code = _s(j['itemCode']),
        name = _s(j['itemName']),
        price = _d(j['price']),
        inStock = _d(j['inStock']);
  final int itemId;
  final String code, name;
  final double price, inStock;
}

class UniformLine {
  UniformLine.fromJson(Map<String, dynamic> j)
      : id = _i(j['id']),
        itemId = _i(j['itemId']),
        item = _s(j['itemName']),
        quantity = _i(j['quantity']),
        unitPrice = _d(j['unitPrice']),
        released = _i(j['quantityReleased']);
  final int id, itemId, quantity, released;
  final String item;
  final double unitPrice;
  int get outstanding => quantity - released;
}

class StudentCharge {
  StudentCharge.fromJson(Map<String, dynamic> j)
      : id = _i(j['id']),
        number = _s(j['invoiceNumber']),
        studentId = _i(j['studentId']),
        studentNumber = _s(j['studentNumber']),
        studentName = _s(j['studentName']),
        className = _s(j['className']),
        description = _s(j['description']),
        period = _s(j['period']),
        bucket = _s(j['bucket']),
        ledgerLine = _s(j['ledgerLine']),
        amount = _d(j['amount']),
        paid = _d(j['amountPaid']),
        balance = _d(j['balance']),
        status = _s(j['status']),
        dueDate = _dt(j['dueDate']),
        coversFrom = _dt(j['coversFrom']),
        coversTo = _dt(j['coversTo']),
        lines = _l(j['uniformLines'], UniformLine.fromJson),
        raisedAt = _dt(j['raisedAt']),
        cancelledBy = _s(j['cancelledBy']),
        cancellationReason = _s(j['cancellationReason']);
  final int id, studentId;
  final String number, studentNumber, studentName, className, description, period, bucket, ledgerLine, status;
  final String cancelledBy, cancellationReason;
  final double amount, paid, balance;
  final DateTime? dueDate, coversFrom, coversTo, raisedAt;
  final List<UniformLine> lines;
  String get title => period.isEmpty ? description : '$description, $period';
}

class ReceiptLine {
  ReceiptLine.fromJson(Map<String, dynamic> j)
      : invoice = _s(j['invoiceNumber']),
        description = _s(j['description']),
        period = _s(j['period']),
        ledgerLine = _s(j['ledgerLine']),
        amount = _d(j['amount']);
  final String invoice, description, period, ledgerLine;
  final double amount;
  String get title => period.isEmpty ? description : '$description, $period';
}

class StudentReceipt {
  StudentReceipt.fromJson(Map<String, dynamic> j)
      : id = _i(j['id']),
        number = _s(j['receiptNumber']),
        studentId = _i(j['studentId']),
        studentNumber = _s(j['studentNumber']),
        studentName = _s(j['studentName']),
        className = _s(j['className']),
        bucket = _s(j['bucket']),
        method = _s(j['method']),
        amount = _d(j['amount']),
        tendered = _dn(j['tendered']),
        change = _d(j['changeGiven']),
        fromImprest = j['changeFromImprest'] == true,
        restoredAt = _dt(j['imprestRestoredAt']),
        restoredBy = _s(j['imprestRestoredBy']),
        reference = _s(j['reference']),
        paidBy = _s(j['paidBy']),
        receivedBy = _s(j['receivedBy']),
        receivedAt = _dt(j['receivedAt']),
        status = _s(j['status']),
        reversedBy = _s(j['reversedBy']),
        reversalReason = _s(j['reversalReason']),
        lines = _l(j['lines'], ReceiptLine.fromJson);
  final int id, studentId;
  final String number, studentNumber, studentName, className, bucket, method, reference, paidBy, receivedBy, status;
  final String restoredBy, reversedBy, reversalReason;
  final double amount, change;
  final double? tendered;
  final bool fromImprest;
  final DateTime? restoredAt, receivedAt;
  final List<ReceiptLine> lines;
  bool get reversed => status == 'REVERSED';
}

class UniformReleaseNote {
  UniformReleaseNote.fromJson(Map<String, dynamic> j)
      : number = _s(j['releaseNumber']),
        invoice = _s(j['invoiceNumber']),
        items = _s(j['items']),
        receivedBy = _s(j['receivedBy']),
        releasedBy = _s(j['releasedBy']),
        at = _dt(j['releasedAt']),
        storesSignatureId = _i(j['storesSignatureId']),
        recipientSignatureId = _i(j['recipientSignatureId']);
  final String number, invoice, items, receivedBy, releasedBy;
  final DateTime? at;
  final int storesSignatureId, recipientSignatureId;
}

class StudentAccount {
  StudentAccount.fromJson(Map<String, dynamic> j)
      : student = Student.fromJson(_m(j['student'])),
        charges = _l(j['charges'], StudentCharge.fromJson),
        receipts = _l(j['payments'], StudentReceipt.fromJson),
        releases = _l(j['releases'], UniformReleaseNote.fromJson);
  final Student student;
  final List<StudentCharge> charges;
  final List<StudentReceipt> receipts;
  final List<UniformReleaseNote> releases;
}

class BucketTotal {
  BucketTotal.fromJson(Map<String, dynamic> j)
      : bucket = _s(j['bucket']),
        ledgerLine = _s(j['ledgerLine']),
        amount = _d(j['amount']);
  final String bucket, ledgerLine;
  final double amount;
}

class StudentCollections {
  StudentCollections.fromJson(Map<String, dynamic> j)
      : total = _d(j['total']),
        byBucket = _l(j['byBucket'], BucketTotal.fromJson),
        owing = _l(j['owing'], BucketTotal.fromJson),
        byMethod = {for (final m in _l(j['byMethod'], (x) => x)) _s(m['method']): _d(m['amount'])},
        receipts = _l(j['receipts'], StudentReceipt.fromJson);
  final double total;
  final List<BucketTotal> byBucket, owing;
  final Map<String, double> byMethod;
  final List<StudentReceipt> receipts;
}

/// The change imprest register (FRM-76).
class ChangeImprest {
  ChangeImprest.fromJson(Map<String, dynamic> j)
      : ceiling = _d(j['ceiling']),
        inBox = _d(j['inBox']),
        toRestore = _d(j['toRestore']),
        restoreFrom = _l(j['restoreFrom'], BucketTotal.fromJson),
        uses = _l(j['uses'], StudentReceipt.fromJson);
  final double ceiling, inBox, toRestore;
  final List<BucketTotal> restoreFrom;
  final List<StudentReceipt> uses;
}

/// Receipts of one day and bucket that are not in HP4 yet.
class Hp4Waiting {
  Hp4Waiting.fromJson(Map<String, dynamic> j)
      : bucket = _s(j['bucket']),
        day = _dt(j['day']) ?? DateTime(2000),
        receipts = _i(j['receipts']),
        amount = _d(j['amount']);
  final String bucket;
  final DateTime day;
  final int receipts;
  final double amount;
}

class Diner {
  Diner.fromJson(Map<String, dynamic> j)
      : number = _s(j['studentNumber']),
        name = _s(j['fullName']),
        section = _s(j['section']),
        className = _s(j['className']),
        residence = _s(j['residence']),
        entitlement = _s(j['entitlement']),
        paidUntil = _dt(j['paidUntil']);
  final String number, name, section, className, residence, entitlement;
  final DateTime? paidUntil;
}

class DinersList {
  DinersList.fromJson(Map<String, dynamic> j)
      : boarders = _i(j['boarders']),
        dayScholars = _i(j['dayScholars']),
        diners = _l(j['diners'], Diner.fromJson);
  final int boarders, dayScholars;
  final List<Diner> diners;
}

/// One method per student endpoint.
extension StudentRepo on Repo {
  Future<List<Student>> students() async => _l(await api.get('/students'), Student.fromJson);
  Future<StudentAccount> studentAccount(int id) async => StudentAccount.fromJson(_m(await api.get('/students/$id')));
  Future<void> saveStudent(int? id, Map<String, dynamic> body) =>
      id == null ? api.post('/students', body: body) : api.put('/students/$id', body: body);

  Future<List<FeeType>> feeTypes() async => _l(await api.get('/fee-types'), FeeType.fromJson);
  Future<void> saveFeeType(int? id, Map<String, dynamic> body) =>
      id == null ? api.post('/fee-types', body: body) : api.put('/fee-types/$id', body: body);
  Future<List<UniformPrice>> uniformPrices() async => _l(await api.get('/uniform-prices'), UniformPrice.fromJson);
  Future<void> setUniformPrice(int itemId, double price) => api.put('/uniform-prices/$itemId', body: {'price': price});

  Future<void> chargeStudent(Map<String, dynamic> body) => api.post('/student-charges', body: body);
  Future<Map<String, dynamic>> chargeMany(Map<String, dynamic> body) async =>
      _m(await api.post('/student-charges/bulk', body: body));
  Future<void> invoiceUniforms(int studentId, List<Map<String, dynamic>> lines) =>
      api.post('/student-charges/uniforms', body: {'studentId': studentId, 'lines': lines});
  Future<void> cancelCharge(int id, String reason) =>
      api.post('/student-charges/$id/cancel', body: {'reason': reason.trim()});

  Future<StudentReceipt> receiveStudentPayment(Map<String, dynamic> body) async =>
      StudentReceipt.fromJson(_m(await api.post('/student-payments', body: body)));
  Future<void> reverseReceipt(int id, String reason) =>
      api.post('/student-payments/$id/reverse', body: {'reason': reason.trim()});
  Future<StudentCollections> studentCollections(DateTime from, DateTime to) async => StudentCollections.fromJson(
      _m(await api.get('/student-payments/collections', query: {'from': isoDate(from), 'to': isoDate(to)})));

  Future<List<Hp4Waiting>> hp4Waiting() async => _l(await api.get('/student-payments/hp4'), Hp4Waiting.fromJson);
  Future<void> postStudentMoneyToHp4(String bucket, DateTime upTo, double amount) =>
      api.post('/student-payments/hp4', body: {'bucket': bucket, 'upTo': isoDate(upTo), 'amount': amount});

  Future<ChangeImprest> changeImprest() async => ChangeImprest.fromJson(_m(await api.get('/change-imprest')));
  Future<void> restoreImprest(double amount) => api.post('/change-imprest/restore', body: {'amount': amount});

  Future<List<StudentCharge>> uniformsToRelease() async =>
      _l(await api.get('/uniform-releases/pending'), StudentCharge.fromJson);
  Future<void> releaseUniforms(int chargeId, Map<String, dynamic> body) =>
      api.post('/uniform-releases/invoice/$chargeId', body: body);
  Future<DinersList> diners(DateTime day) async =>
      DinersList.fromJson(_m(await api.get('/diners', query: {'day': isoDate(day)})));
}

final studentsP = FutureProvider.autoDispose<List<Student>>((ref) => ref.watch(repoProvider).students());
final studentAccountP = FutureProvider.autoDispose
    .family<StudentAccount, int>((ref, id) => ref.watch(repoProvider).studentAccount(id));
final feeTypesP = FutureProvider.autoDispose<List<FeeType>>((ref) => ref.watch(repoProvider).feeTypes());
final uniformPricesP =
    FutureProvider.autoDispose<List<UniformPrice>>((ref) => ref.watch(repoProvider).uniformPrices());
final studentCollectionsP = FutureProvider.autoDispose.family<StudentCollections, ({DateTime from, DateTime to})>(
    (ref, r) => ref.watch(repoProvider).studentCollections(r.from, r.to));
final changeImprestP = FutureProvider.autoDispose<ChangeImprest>((ref) => ref.watch(repoProvider).changeImprest());
final hp4WaitingP = FutureProvider.autoDispose<List<Hp4Waiting>>((ref) => ref.watch(repoProvider).hp4Waiting());
final uniformsToReleaseP =
    FutureProvider.autoDispose<List<StudentCharge>>((ref) => ref.watch(repoProvider).uniformsToRelease());
final dinersP =
    FutureProvider.autoDispose.family<DinersList, DateTime>((ref, day) => ref.watch(repoProvider).diners(day));

/// Called by refreshAll after every action.
void refreshStudents(WidgetRef ref) {
  ref.invalidate(studentsP);
  ref.invalidate(studentAccountP);
  ref.invalidate(feeTypesP);
  ref.invalidate(uniformPricesP);
  ref.invalidate(studentCollectionsP);
  ref.invalidate(changeImprestP);
  ref.invalidate(hp4WaitingP);
  ref.invalidate(uniformsToReleaseP);
  ref.invalidate(dinersP);
}
