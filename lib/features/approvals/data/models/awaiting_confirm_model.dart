import '../../domain/entities/awaiting_confirm.dart';
import '../../domain/entities/pending_approval.dart';

/// The server gives the student 60 s to confirm by default, 5 minutes at
/// most (`kiosk_idle_timeout_seconds`). Keeping the wait in this range means
/// a wrong phone clock can't hide a request at once or leave it up for hours.
const _minWait = Duration(minutes: 1);
const _maxWait = Duration(minutes: 5);

/// Time for the server to notice the deadline passed and say so.
const _expiryGrace = Duration(seconds: 30);

/// Parses an `approval.statusChanged` payload (tams-backend
/// `KioskSessions.ApprovalStatusAsync`) that came at [receivedAt]:
///
/// ```json
/// {"sessionId": "...", "status": "AWAITING_CONFIRM", "failureCode": null,
///  "student": {"id", "studentNo", "fullName"},
///  "items": [{"id", "assetCode", "name"}],
///  "destinationRoom": {"id", "code", "name"},
///  "classLengthMinutes": 90, "expiresAt": "...", "completedAt": null,
///  "loans": []}
/// ```
///
/// Returns null without a session or items, as there's nothing to show.
AwaitingConfirm? parseAwaitingConfirm(
  Map<String, Object?> json, {
  required DateTime receivedAt,
}) {
  final sessionId = _string(json['sessionId']);
  final rawItems = json['items'];
  final items = <ApprovalItem>[];
  final assetIds = <String>{};
  if (rawItems is List) {
    for (final i in rawItems.whereType<Map>()) {
      final code = _string(i['assetCode']) ?? '';
      final name = _string(i['name']) ?? code;
      if (name.isEmpty) continue;
      items.add(ApprovalItem(name: name, assetCode: code));
      if (_string(i['id']) case final id?) assetIds.add(id.toLowerCase());
    }
  }
  if (sessionId == null || items.isEmpty) return null;

  final student = json['student'];
  final room = json['destinationRoom'];
  final roomId = room is Map ? _string(room['id']) : null;
  final minutes = json['classLengthMinutes'];
  return AwaitingConfirm(
    sessionId: sessionId,
    items: items,
    assetIds: assetIds,
    hideAt: _hideAt(json['expiresAt'], receivedAt),
    studentName: student is Map ? _string(student['fullName']) : null,
    room: room is Map && roomId != null
        ? Room(
            id: roomId,
            code: _string(room['code']) ?? '',
            name: _string(room['name']) ?? '',
          )
        : null,
    classLength: minutes is num ? Duration(minutes: minutes.toInt()) : null,
  );
}

DateTime _hideAt(Object? expiresAt, DateTime receivedAt) {
  final expiry = expiresAt is String ? DateTime.tryParse(expiresAt) : null;
  var wait = expiry?.difference(receivedAt) ?? _maxWait;
  if (wait < _minWait) wait = _minWait;
  if (wait > _maxWait) wait = _maxWait;
  return receivedAt.add(wait + _expiryGrace);
}

String? _string(Object? value) =>
    value is String && value.trim().isNotEmpty ? value : null;
