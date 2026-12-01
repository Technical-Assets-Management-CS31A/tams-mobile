import 'pending_approval.dart';

/// A request I approved that the student hasn't confirmed at the kiosk yet.
/// It isn't a loan until they do, so `GET /loans` leaves it out.
class AwaitingConfirm {
  const AwaitingConfirm({
    required this.sessionId,
    required this.items,
    required this.assetIds,
    required this.hideAt,
    this.studentName,
    this.room,
    this.classLength,
  }) : assert(items.length > 0);

  /// The kiosk session id, as in [PendingApproval.id].
  final String sessionId;

  /// Everything being borrowed; never empty.
  final List<ApprovalItem> items;

  /// The ids of [items], to recognise their loans (`LoanDetail.assetId`).
  final Set<String> assetIds;

  /// When to stop showing this if the event that ends it never came, on
  /// the phone's clock.
  final DateTime hideAt;

  final String? studentName;
  final Room? room;
  final Duration? classLength;

  bool isStale(DateTime now) => !now.isBefore(hideAt);
}
