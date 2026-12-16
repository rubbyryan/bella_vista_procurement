import 'package:bella_vista_procurement/core/models.dart';
import 'package:bella_vista_procurement/core/requisition_progress.dart';
import 'package:bella_vista_procurement/core/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Advance advance(String status,
          {String? goodsAt, String? stockAt, String requester = '', bool overdue = false}) =>
      Advance.fromJson({
        'id': 1,
        'advanceNumber': 'BVC-ADV-2026-00001',
        'status': status,
        'amount': 250,
        'overdue': overdue,
        'goodsReceivedAt': goodsAt,
        'stockAddedAt': stockAt,
        'requester': requester,
        'vouchers': [
          {'id': 9, 'voucherNumber': 'BVC-PV-2026-00001', 'status': 'CANCELLED', 'amount': 250},
        ],
      });
  String now(List<StepInfo> s) => s.firstWhere((x) => x.state == BVStepState.current).label;

  test('an advance moves from payment to goods to acquittal', () {
    expect(now(advance('AWAITING_PAYMENT').steps), 'Paid out');
    expect(now(advance('ISSUED').steps), 'Goods in');
    expect(now(advance('ISSUED', goodsAt: '2026-12-16T10:00:00').steps), 'Acquitted');
    expect(advance('ACQUITTED').steps.every((s) => s.state == BVStepState.done), isTrue);
    expect(advance('CANCELLED').steps.last.state, BVStepState.rejected);
  });

  test('goods bought for a requisition wait for the requester to sign (PROC-003 3.6)', () {
    const t = '2026-12-16T10:00:00';
    expect(now(advance('ISSUED', requester: 'matron').steps), 'Goods checked');
    final waiting = advance('ISSUED', requester: 'matron', goodsAt: t);
    expect(now(waiting.steps), 'Requester signed');
    expect(waiting.awaitingRequesterSignature, isTrue);
    expect(now(advance('ISSUED', requester: 'matron', goodsAt: t, stockAt: t).steps), 'Acquitted');
    expect(advance('ACQUITTED', requester: 'matron').steps.length, 5);
    expect(advance('ISSUED', goodsAt: t, stockAt: t).awaitingRequesterSignature, isFalse);
  });

  test('OD signatures are read from the request', () {
    final q = PettyRequest.fromJson({'id': 2, 'type': 'INITIAL', 'status': 'APPROVED', 'ceiling': 400, 'amount': 400,
      'od1Signature': {'id': 11}, 'od1Comment': 'ok', 'od2Signature': {'id': 12}});
    expect(q.od1SignatureId, 11);
    expect(q.od2SignatureId, 12);
    expect(q.od1Comment, 'ok');
  });

  test('holidays parse', () {
    final h = Holiday.fromJson({'id': 1, 'date': '2026-12-25', 'name': 'Christmas Day'});
    expect(h.date, DateTime(2026, 12, 25));
  });

  test('a cancelled voucher does not count as the advance voucher', () {
    expect(advance('AWAITING_PAYMENT').activeVoucher, isNull);
  });

  PettyRequest request(String status, {List<Map<String, dynamic>> vouchers = const []}) =>
      PettyRequest.fromJson({'id': 2, 'requestNumber': 'BVC-PCR-2026-00001', 'type': 'TOP_UP', 'status': status,
        'ceiling': 400, 'amount': 75, 'vouchers': vouchers});

  test('a petty cash request waits for the ODs, then the voucher, then payment', () {
    expect(now(request('PENDING_OD_APPROVAL').steps), 'OD1 / OD2');
    expect(now(request('APPROVED').steps), 'Voucher');
    expect(now(request('APPROVED', vouchers: [
      {'id': 3, 'voucherNumber': 'BVC-PV-2026-00002', 'status': 'PENDING_OM_REVIEW', 'amount': 75},
    ]).steps), 'Paid into box');
    expect(request('FUNDED').steps.every((s) => s.state == BVStepState.done), isTrue);
  });

  test('vouchers say what they pay for', () {
    final v = PaymentVoucher.fromJson({'id': 1, 'purpose': 'PETTY_CASH', 'pettyCashRequestId': 2, 'approval': {}});
    expect(v.purposeLabel, 'Petty cash');
    expect(v.poId, 0);
    expect(PaymentVoucher.fromJson({'id': 1, 'approval': {}}).isSupplierInvoice, isTrue);
  });
}
