import 'package:flutter_test/flutter_test.dart';
import 'package:bella_vista_procurement/core/models.dart';
import 'package:bella_vista_procurement/features/admin/stock_levels_dialog.dart';

void main() {
  test('stock levels: all above 0 and in order', () {
    expect(levelsProblem(5, 10, 50), isNull);
    expect(levelsProblem(0, 10, 50), isNotNull);
    expect(levelsProblem(10, 5, 50), isNotNull);
    expect(levelsProblem(5, 50, 10), isNotNull);
    expect(levelsProblem(null, 10, 50), isNotNull);
  });

  test('items without a maximum level count as not set', () {
    final i = Item.fromJson({'id': 1, 'minimumStockLevel': 5, 'reorderLevel': 10});
    expect(i.levelsSet, isFalse);
    final j = Item.fromJson({'id': 2, 'minimumStockLevel': 5, 'reorderLevel': 10, 'maximumStockLevel': 50});
    expect(j.levelsSet, isTrue);
  });

  test('issue notes read their signatures', () {
    final s = StockIssue.fromJson({
      'id': 1, 'issueNumber': 'BVC-ISS-1', 'issuedBy': 'Sam', 'receivedBy': 'Chef',
      'storesSignatureId': 7, 'recipientSignatureId': 8, 'witnessName': 'Grace', 'witnessSignatureId': 9,
    });
    expect(s.storesSignatureId, 7);
    expect(s.recipientSignatureId, 8);
    expect(s.witnessSignatureId, 9);
    expect(s.witnessName, 'Grace');
  });

  test('deliveries and vouchers carry the request and requisition numbers', () {
    final g = Grv.fromJson({'id': 1, 'grvNumber': 'G1', 'purchaseRequestNumber': 'PR1', 'requisitionNumber': 'REQ1'});
    expect(g.prNumber, 'PR1');
    expect(g.reqNumber, 'REQ1');
  });

  test('restock requisitions are flagged', () {
    final r = Requisition.fromJson({'id': 1, 'requisitionNumber': 'BVC-REQ-1', 'status': 'CONVERTED_TO_PURCHASE', 'restock': true});
    expect(r.restock, isTrue);
  });

  test('usage report parses', () {
    final u = UsageReport.fromJson({
      'from': '2026-09-19', 'to': '2026-12-17', 'days': 90, 'forDays': 30,
      'items': [
        {'itemId': 1, 'itemName': 'Rice', 'issued': 300, 'perMonth': 100, 'onHand': 50, 'daysOfCover': 15,
         'neededForPeriod': 100, 'toBuy': 50, 'belowReorder': true,
         'byDepartment': [{'department': 'Kitchen / Dining', 'issued': 300}]},
      ],
    });
    expect(u.items.single.toBuy, 50);
    expect(u.items.single.byDepartment.single.department, 'Kitchen / Dining');
  });

  test('quotations know whether a file is attached', () {
    final q = Quotation.fromJson({'id': 1, 'supplierName': 'Acme', 'amount': 450,
      'attachment': {'fileName': 'acme.pdf', 'contentType': 'application/pdf', 'sizeBytes': 1234}});
    expect(q.hasFile, isTrue);
    expect(Quotation.fromJson({'id': 2, 'supplierName': 'B', 'amount': 1}).hasFile, isFalse);
  });
}
