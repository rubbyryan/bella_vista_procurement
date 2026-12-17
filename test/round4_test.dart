import 'package:flutter_test/flutter_test.dart';
import 'package:bella_vista_procurement/core/models.dart';
import 'package:bella_vista_procurement/core/widgets.dart';
import 'package:bella_vista_procurement/core/role_guide.dart';
import 'package:bella_vista_procurement/core/user_store.dart';

void main() {
  test('device names from browser user agents', () {
    expect(deviceName('Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120.0 Safari/537.36'),
        'Chrome on Windows');
    expect(deviceName('Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/120.0 Mobile Safari/537.36'),
        'Chrome on Android');
    expect(deviceName('Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Version/17.0 Safari/604.1'),
        'Safari on iPhone/iPad');
    expect(deviceName('Mozilla/5.0 (Windows NT 10.0) Chrome/120.0 Safari/537.36 Edg/120.0'), 'Edge on Windows');
    expect(deviceName(''), 'Unknown device');
  });

  test('priority labels in lists', () {
    expect(priorityRef('REQ-0001', 'URGENT'), 'REQ-0001 · Urgent');
    expect(priorityRef('REQ-0001', 'HIGH'), 'REQ-0001 · High');
    expect(priorityRef('REQ-0001', 'NORMAL'), 'REQ-0001');
  });

  test('requisition priority defaults to normal', () {
    final r = Requisition.fromJson({'id': 1, 'requisitionNumber': 'R1', 'status': 'NEW', 'items': []});
    expect(r.priority, 'NORMAL');
    expect(r.urgent, isFalse);
    final u = Requisition.fromJson(
        {'id': 2, 'requisitionNumber': 'R2', 'status': 'NEW', 'items': [], 'priority': 'URGENT', 'priorityReason': 'Gas ran out'});
    expect(u.urgent, isTrue);
    expect(u.priorityReason, 'Gas ran out');
  });

  test('management summary parsing', () {
    final m = ManagementSummary.fromJson({
      'from': '2026-12-01',
      'to': '2026-12-17',
      'requisitions': {'raised': 3, 'urgentOpen': 1},
      'payments': {'amountPaid': 120.5},
      'exceptionCounts': {'ADVANCE_OVERDUE': 1, 'SLOW_APPROVAL': 2},
      'exceptions': [
        {'kind': 'ADVANCE_OVERDUE', 'reference': 'ADV1', 'detail': 'd', 'link': '/app/advances/1', 'rule': 'FIN-028 s.6'}
      ],
    });
    expect(m.n('requisitions', 'raised'), 3);
    expect(m.v('payments', 'amountPaid'), 120.5);
    expect(m.n('stock', 'issues'), 0);
    expect(m.exceptionTotal, 3);
    expect(m.exceptions.single.label, 'Advance not acquitted');
  });

  test('notification and session parsing', () {
    final n = AppNotification.fromJson({'id': 5, 'title': 'T', 'body': 'B', 'link': '/app/x', 'createdAt': '2026-12-17T10:00:00'});
    expect(n.unread, isTrue);
    final s = DeviceSession.fromJson({'id': 1, 'username': 'u', 'device': 'Firefox/120 (X11; Linux)', 'current': true});
    expect(s.current, isTrue);
    expect(s.deviceLabel, 'Firefox on Linux');
  });

  test('every role has a description', () {
    for (final r in Role.values) {
      expect(guideForAppRole(r), isNotNull, reason: '$r');
    }
    for (final b in kBackendRoles) {
      expect(guideForCode(b.code), isNotNull, reason: b.code);
    }
    expect(guideForCode('CHEF')!.title, 'Requester');
    expect(guideForCode('HOA')!.title, startsWith('Head Office'));
    expect(guideForCode('RA')!.can.first, contains('payment vouchers'));
  });
}
