import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/brand.dart';
import '../../../../core/utils/time_format.dart';
import '../../domain/entities/loan_detail.dart';

/// A row of My Loans or Loan History: the item, who has it and where, its
/// live status, and the countdown to when it is due back (grace included).
/// A closed loan says when it ended instead.
///
/// In the login screen's flat style, like the freeze banner: a white card
/// with a hairline (red while urgent), a status-tinted item tile beside the
/// title, the status as a pill, and the countdown in a tinted panel.
class LoanCard extends StatelessWidget {
  const LoanCard({
    super.key,
    required this.loan,
    required this.now,
    this.onTap,
  });

  final LoanDetail loan;
  final DateTime now;
  final VoidCallback? onTap;

  static final _radius = BorderRadius.circular(16);

  @override
  Widget build(BuildContext context) {
    final status = loan.liveStatus(now);
    final (color, _) = statusColors(status);
    final who = [
      loan.assetCode,
      if (loan.borrower case final b?)
        loan.sectionCode == null ? b : '$b (${loan.sectionCode})',
    ].where((s) => s.isNotEmpty).join(' · ');

    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: _radius,
        side: BorderSide(
          color: status.isUrgent
              ? BrandColors.error.withValues(alpha: 0.25)
              : BrandColors.line,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LoanCardHeader(
                title: loan.assetName.isEmpty ? loan.loanNo : loan.assetName,
                who: who,
                room: loan.room,
                color: color,
                status: LiveStatusChip(status: status),
              ),
              if (_countdown(status) case final countdown?) ...[
                const SizedBox(height: 14),
                countdown,
              ],
              if (_transit(status) case final transit?) ...[
                const SizedBox(height: 10),
                transit,
              ],
              if (_ended() case final ended?) ...[
                const SizedBox(height: 14),
                const Divider(height: 1, thickness: 1, color: BrandColors.line),
                const SizedBox(height: 12),
                ended,
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// "Due in 1 h 05 min", or "Overdue by 12:04" once past due, in a panel
  /// tinted by urgency.
  Widget? _countdown(LoanLiveStatus status) {
    final due = loan.dueAt;
    final left = loan.dueIn(now);
    if (!loan.isOpen || due == null || left == null) return null;
    final overdue = status == LoanLiveStatus.overdue;
    // Under 15 minutes left: time to remind the class.
    final soon = !overdue && left < const Duration(minutes: 15);
    final (color, background) = overdue
        ? (BrandColors.error, BrandColors.errorBg)
        : soon
        ? (BrandColors.warning, BrandColors.warningBg)
        : (BrandColors.primary, BrandColors.primary.withValues(alpha: 0.06));

    final grace = loan.graceMinutes;
    final classEnds = loan.classEndsAt;
    final detail = overdue
        ? 'Was due ${formatClock(due)}'
        : [
            'Due ${formatClock(due)}',
            if (classEnds != null && grace != null)
              'class ends ${formatClock(classEnds)} + $grace min grace'
            else if (grace != null)
              'includes $grace min grace',
          ].join(' · ');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            overdue ? Icons.alarm_rounded : Icons.timer_outlined,
            size: 20,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  overdue
                      ? 'Overdue by ${formatCountdown(left)}'
                      : 'Due in ${formatCountdown(left)}',
                  key: ValueKey('countdown-${loan.id}'),
                  style:
                      brandText(
                        15,
                        weight: FontWeight.w700,
                        color: color,
                        ls: -0.2,
                      ).copyWith(
                        height: 1.3,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
                const SizedBox(height: 1),
                Text(
                  detail,
                  style: brandText(
                    12.5,
                    color: BrandColors.muted,
                  ).copyWith(height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// For a closed loan: "Checked out 18 Nov, 1:00 PM · returned 3:05 PM".
  Widget? _ended() {
    if (loan.isOpen) return null;
    final out = loan.checkedOutAt;
    String sameDay(DateTime at) =>
        DateUtils.isSameDay(at.toLocal(), out.toLocal())
        ? formatClock(at)
        : formatDateTime(at, now: now);
    final end = switch (loan.status) {
      'RETURNED' =>
        loan.returnedAt == null
            ? 'returned'
            : 'returned ${sameDay(loan.returnedAt!)}',
      'MISSING' =>
        loan.missingAt == null
            ? 'marked missing'
            : 'marked missing ${sameDay(loan.missingAt!)}',
      'CANCELLED' => 'cancelled',
      _ => null,
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: Icon(
            Icons.schedule_rounded,
            size: 15,
            color: BrandColors.faint,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            ['Checked out ${formatDateTime(out, now: now)}', ?end].join(' · '),
            key: ValueKey('ended-${loan.id}'),
            style: brandText(
              13,
              color: BrandColors.muted,
            ).copyWith(height: 1.35),
          ),
        ),
      ],
    );
  }

  /// While in transit: how long the student has left to tap in at the room.
  Widget? _transit(LoanLiveStatus status) {
    final deadline = loan.transitDeadlineAt;
    if (status != LoanLiveStatus.inTransit || deadline == null) return null;
    final left = deadline.difference(now);
    final late = left.isNegative;
    final color = late ? BrandColors.error : BrandColors.muted;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(
            late ? Icons.error_outline_rounded : Icons.directions_walk_rounded,
            size: 15,
            color: late ? BrandColors.error : BrandColors.faint,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            late
                ? 'Not checked in at the room in time'
                : 'Check in at the room within ${formatCountdown(left)}',
            style: brandText(13, color: color).copyWith(height: 1.35),
          ),
        ),
      ],
    );
  }
}

/// The top of a My Loans card: the item's tile, its name, who has it and
/// where, and its [status] pill. [color] tints the tile.
class LoanCardHeader extends StatelessWidget {
  const LoanCardHeader({
    super.key,
    required this.title,
    required this.who,
    required this.room,
    required this.color,
    required this.status,
  });

  final String title;

  /// Left out when empty, as is [room] when null.
  final String who;
  final String? room;
  final Color color;
  final Widget status;

  @override
  Widget build(BuildContext context) {
    final detail = brandText(
      13,
      color: BrandColors.muted,
    ).copyWith(height: 1.35);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ItemTile(color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Wraps rather than cuts off.
              Text(
                title,
                style: brandText(
                  16,
                  weight: FontWeight.w600,
                  ls: -0.3,
                ).copyWith(height: 1.3),
              ),
              if (who.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(who, style: detail),
              ],
              if (room case final room?) ...[
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.meeting_room_outlined,
                        size: 15,
                        color: BrandColors.faint,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(child: Text(room, style: detail)),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        status,
      ],
    );
  }
}

/// The item's tile, tinted with the status colour, so closed loans read
/// grey and urgent ones red at a glance.
class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 44,
    height: 44,
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(Icons.inventory_2_outlined, size: 22, color: color),
  );
}

/// The foreground and background for [status]: red while urgent, amber in
/// transit, green once in the room, brand blue at the counter, grey once
/// closed.
(Color, Color) statusColors(LoanLiveStatus status) => switch (status) {
  _ when status.isUrgent => (BrandColors.error, BrandColors.errorBg),
  LoanLiveStatus.inTransit => (BrandColors.warning, BrandColors.warningBg),
  LoanLiveStatus.verifiedInRoom => (BrandColors.success, BrandColors.successBg),
  LoanLiveStatus.atCounter => (
    BrandColors.primary,
    BrandColors.primary.withValues(alpha: 0.1),
  ),
  _ => (BrandColors.muted, BrandColors.field),
};

/// At Counter, In Transit, Verified in Room, Overdue..., as a brand pill
/// coloured by urgency.
class LiveStatusChip extends StatelessWidget {
  const LiveStatusChip({super.key, required this.status});

  final LoanLiveStatus status;

  @override
  Widget build(BuildContext context) {
    final (color, background) = statusColors(status);
    return BrandPill(status.label, color: color, background: background);
  }
}
