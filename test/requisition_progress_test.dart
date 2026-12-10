import 'package:bella_vista_procurement/core/models.dart';
import 'package:bella_vista_procurement/core/requisition_progress.dart';
import 'package:bella_vista_procurement/core/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Requisition _req(String status, {int quantity = 10, int? recommended, int available = 10}) => Requisition.fromJson({
      'id': 1,
      'requisitionNumber': 'BVC-REQ-2026-00001',
      'status': status,
      'items': [
        {
          'id': 5,
          'itemId': 7,
          'itemName': 'Bond paper',
          'quantity': quantity,
          'quantityAvailable': recommended == null ? null : available,
          'quantityRecommended': recommended,
          'quantityShortage': recommended == null ? null : (recommended > available ? recommended - available : 0),
          'storesVerified': recommended != null,
        }
      ],
    });

PurchaseRequest _pr(String status, {List<String> awaiting = const [], List<Map<String, dynamic>> history = const []}) =>
    PurchaseRequest.fromJson({
      'id': 3,
      'requestNumber': 'BVC-PR-2026-00001',
      'requisition': {'id': 1, 'requisitionNumber': 'BVC-REQ-2026-00001'},
      'status': status,
      'estimatedTotal': 1500,
      'items': [],
      'approval': {
        'requiredSteps': ['OPERATIONS_MANAGER', 'OD1', 'OD2', 'RA'],
        'awaiting': awaiting,
        'history': history,
      },
    });

void main() {
  test('in-stock requisition shows the five basic steps', () {
    final p = progressFor(_req('PENDING_HEAD_APPROVAL', recommended: 10));
    expect(p.stages.map((s) => s.label), ['Raised', 'Stores check', 'Head', 'OM', 'Issued']);
    expect(p.done, 2);
    expect(p.headline, 'Waiting for the Headmaster to approve.');
  });

  test('issued requisition is complete', () {
    final p = progressFor(_req('RESOLVED', recommended: 10));
    expect(p.complete, isTrue);
    expect(p.steps.every((s) => s.state == BVStepState.done), isTrue);
  });

  test('purchase signatures appear on the requester progress', () {
    final pr = _pr('PENDING_DIRECTORATE_APPROVAL', awaiting: [
      'OD1',
      'OD2'
    ], history: [
      {'step': 'OPERATIONS_MANAGER', 'decision': 'APPROVED', 'approver': {'fullName': 'T OM'}},
    ]);
    final p = progressFor(_req('READY_FOR_ISSUE', recommended: 10, available: 0), prs: [pr]);
    expect(p.headline, 'Waiting for OD1 and OD2 to sign the purchase request.');
    expect(pr.stepState('OPERATIONS_MANAGER'), BVStepState.done);
    expect(pr.stepState('RA'), BVStepState.todo);
    // Nothing was in stock, so the requester is not told to collect anything yet.
    expect(p.stages.last.state, BVStepState.todo);
  });

  test('a rejected purchase request shows who rejected it and why', () {
    final pr = _pr('REJECTED', history: [
      {'step': 'OPERATIONS_MANAGER', 'decision': 'REJECTED', 'approver': {'fullName': 'T OM'}, 'comment': 'Too expensive'},
    ]);
    final p = progressFor(_req('READY_FOR_ISSUE', recommended: 10, available: 0), prs: [pr]);
    expect(p.rejected, isTrue);
    expect(p.headline, contains('Too expensive'));
  });

  test('purchased items can be collected after delivery', () {
    final po = PurchaseOrder.fromJson({
      'id': 4,
      'status': 'FULLY_RECEIVED',
      'purchaseRequest': {'id': 3},
    });
    final p = progressFor(_req('READY_FOR_ISSUE', recommended: 10, available: 0),
        prs: [_pr('CONVERTED_TO_PO')], pos: [po]);
    expect(p.headline, 'Approved. Ready to collect from Stores.');
    expect(p.done, p.total - 1);
  });

  test('issuable quantity includes what was purchased', () {
    expect(_req('READY_FOR_ISSUE', recommended: 10, available: 0).lines.single.issuable, 10);
    expect(_req('READY_FOR_ISSUE', recommended: 6, available: 10).lines.single.issuable, 6);
    // Reviewed under the old rule: recommended 4 of 4 in stock, 6 recorded as shortage.
    final old = ReqLine.fromJson({
      'quantity': 10,
      'quantityAvailable': 4,
      'quantityRecommended': 4,
      'quantityShortage': 6,
    });
    expect(old.issuable, 10);
  });

  Grv grv(String status, {String? requester = 'chef', String? signedBy}) =>
      Grv.fromJson({'id': 8, 'status': status, 'requester': requester, 'requesterSignedBy': signedBy});
  List<String> labels(Grv g) => [for (final s in g.steps) s.label];
  String now(Grv g) => g.steps.firstWhere((s) => s.state == BVStepState.current).label;

  test('a delivery for a requisition waits for the requester before the OM', () {
    expect(labels(grv('DRAFT')), ['Received', 'Verified', 'Requester', 'OM approves', 'In stock']);
    expect(now(grv('PENDING_REQUESTER_SIGNATURE')), 'Requester');
    expect(now(grv('PENDING_OM_APPROVAL', signedBy: 'T Chef')), 'OM approves');
    expect(grv('FULLY_ACCEPTED', signedBy: 'T Chef').steps.every((s) => s.state == BVStepState.done), isTrue);
  });

  test('a restock delivery has no requester step', () {
    expect(labels(grv('DRAFT', requester: null)), ['Received', 'Verified', 'OM approves', 'In stock']);
    expect(now(grv('PENDING_OM_APPROVAL', requester: null)), 'OM approves');
  });

  test('a delivery verified before signing existed does not claim a signature', () {
    expect(labels(grv('FULLY_ACCEPTED')), isNot(contains('Requester')));
  });
}
