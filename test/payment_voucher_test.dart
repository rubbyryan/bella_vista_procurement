import 'package:bella_vista_procurement/core/models.dart';
import 'package:bella_vista_procurement/core/requisition_progress.dart';
import 'package:bella_vista_procurement/core/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

PaymentVoucher _voucher(String status, List<String> required, {List<String> awaiting = const []}) =>
    PaymentVoucher.fromJson({
      'id': 1,
      'status': status,
      'bucket': 'FEES',
      'ledgerLine': 'BOARDING',
      'approval': {'requiredSteps': required, 'awaiting': awaiting, 'history': []},
    });

void main() {
  test('a voucher of 300 or less needs only the OM', () {
    final v = _voucher('PENDING_OM_REVIEW', ['OPERATIONS_MANAGER'], awaiting: ['OPERATIONS_MANAGER']);
    expect(v.steps.map((s) => s.label), ['Raised', 'OM', 'Paid']);
    expect(v.steps[1].state, BVStepState.current);
  });

  test('a paid voucher shows every circle done', () {
    final v = _voucher('PAID', ['OPERATIONS_MANAGER', 'OD1', 'OD2']);
    expect(v.steps.length, 5);
    expect(v.steps.every((s) => s.state == BVStepState.done), isTrue);
  });

  test('funding shows the bucket and ledger line', () {
    expect(_voucher('PAID', const []).funding, 'Fees: Boarding');
    expect(fundingLabel('TRANSPORT', ''), 'Transport');
  });
}
