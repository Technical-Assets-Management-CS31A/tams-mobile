import 'package:flutter_test/flutter_test.dart';
import 'package:tams_mobile/features/approvals/data/models/awaiting_confirm_model.dart';
import 'package:tams_mobile/features/approvals/domain/entities/pending_approval.dart';

final _received = DateTime.utc(2026, 12, 1, 8);

/// An `approval.statusChanged` payload as tams-backend
/// `KioskSessions.ApprovalStatusAsync` sends it on approve.
Map<String, Object?> _payload() => {
  'sessionId': '60c5271c',
  'status': 'AWAITING_CONFIRM',
  'failureCode': null,
  'student': {'id': 'st-1', 'studentNo': 'SC758', 'fullName': 'First Last'},
  'items': [
    {'id': 'DE6D1704', 'assetCode': 'KT-1', 'name': 'Laptop'},
    {'id': 'de6d1705', 'assetCode': 'KT-2', 'name': 'Mouse'},
  ],
  'destinationRoom': {'id': 'r-1', 'code': 'LAB-101', 'name': 'Lab 1'},
  'classLengthMinutes': 90,
  'expiresAt': '2026-12-01T08:02:00Z',
  'completedAt': null,
  'loans': <Object?>[],
};

void main() {
  test('reads the student, items, room and class length', () {
    final r = parseAwaitingConfirm(_payload(), receivedAt: _received)!;
    expect(r.sessionId, '60c5271c');
    expect(r.studentName, 'First Last');
    expect(r.items.map((i) => (i.name, i.assetCode)), [
      ('Laptop', 'KT-1'),
      ('Mouse', 'KT-2'),
    ]);
    expect(r.assetIds, {'de6d1704', 'de6d1705'});
    expect(r.room, const Room(id: 'r-1', code: 'LAB-101', name: 'Lab 1'));
    expect(r.classLength, const Duration(minutes: 90));
  });

  test('missing details are left out, but not the session or items', () {
    final bare = parseAwaitingConfirm({
      'sessionId': 's1',
      'items': [
        {'assetCode': 'KT-1'},
      ],
    }, receivedAt: _received)!;
    expect(bare.items.single.name, 'KT-1');
    expect(bare.studentName, isNull);
    expect(bare.room, isNull);
    expect(bare.classLength, isNull);

    for (final key in ['sessionId', 'items']) {
      expect(
        parseAwaitingConfirm(_payload()..remove(key), receivedAt: _received),
        isNull,
        reason: key,
      );
    }
  });
}
