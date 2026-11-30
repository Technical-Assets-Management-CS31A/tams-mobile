import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/brand.dart';
import '../../../../core/utils/time_format.dart';
import '../../domain/entities/alert.dart';

/// One alert in the list: kind, title, the student it's about, what
/// happened and when. Unread alerts are bold with a dot.
///
/// In the login screen's flat style, like the loan cards: a white card with
/// a hairline (brand-tinted while unread), a kind-tinted icon tile beside
/// the text, and the penalty, when there is one, in a red panel.
class AlertTile extends StatelessWidget {
  const AlertTile({
    super.key,
    required this.alert,
    required this.now,
    required this.onTap,
  });

  final Alert alert;
  final DateTime now;

  /// Marks the alert read and, when it is about a loan, opens that loan.
  /// Alerts without a loan stay tappable so they can still be marked read.
  final VoidCallback? onTap;

  static final _radius = BorderRadius.circular(16);

  @override
  Widget build(BuildContext context) {
    final (icon, color) = _look(alert.kind);
    final unread = alert.isUnread;
    final who = alert.who;

    return Material(
      color: unread
          ? BrandColors.primary.withValues(alpha: 0.04)
          : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: _radius,
        side: BorderSide(
          color: unread
              ? BrandColors.primary.withValues(alpha: 0.2)
              : BrandColors.line,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _KindTile(icon: icon, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _kindLabel(alert),
                            overflow: TextOverflow.ellipsis,
                            style: brandText(
                              12.5,
                              weight: FontWeight.w600,
                              color: color,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatAge(alert.createdAt, now: now),
                          style: brandText(12, color: BrandColors.faint),
                        ),
                        if (unread) ...[
                          const SizedBox(width: 8),
                          Semantics(
                            label: 'Unread',
                            child: Container(
                              key: const Key('unread-dot'),
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: BrandColors.primary,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    // Wraps rather than cuts off.
                    Text(
                      alert.title,
                      style: brandText(
                        15,
                        weight: unread ? FontWeight.w700 : FontWeight.w600,
                        ls: -0.2,
                      ).copyWith(height: 1.3),
                    ),
                    if (who != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        who,
                        style: brandText(
                          13,
                          weight: FontWeight.w500,
                        ).copyWith(height: 1.35),
                      ),
                    ],
                    if (alert.body.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        alert.body,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: brandText(
                          13,
                          color: BrandColors.muted,
                        ).copyWith(height: 1.35),
                      ),
                    ],
                    if (alert.penaltyTriggered) ...[
                      const SizedBox(height: 10),
                      const _PenaltyNote(),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// "Late arrival · Warning #2", or just the kind.
  static String _kindLabel(Alert alert) {
    final no = alert.warningNo;
    return alert.kind == AlertKind.lateArrival && no != null
        ? '${alert.kind.label} · Warning #$no'
        : alert.kind.label;
  }

  /// The kind's icon and colour: warnings amber, anything needing action
  /// red, other notices grey.
  static (IconData, Color) _look(AlertKind kind) => switch (kind) {
    AlertKind.lateArrival => (Icons.schedule_rounded, BrandColors.warning),
    AlertKind.anomaly => (Icons.wrong_location_outlined, BrandColors.error),
    AlertKind.overdue => (Icons.alarm_rounded, BrandColors.error),
    AlertKind.missing => (Icons.report_outlined, BrandColors.error),
    AlertKind.other => (Icons.notifications_none_rounded, BrandColors.muted),
  };
}

/// The kind's icon on a tile tinted with its colour, like the loan cards'
/// item tile.
class _KindTile extends StatelessWidget {
  const _KindTile({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 44,
    height: 44,
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(icon, size: 22, color: color),
  );
}

/// US-07: the fourth warning froze my approvals.
class _PenaltyNote extends StatelessWidget {
  const _PenaltyNote();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: BrandColors.errorBg,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.lock_outline_rounded,
          size: 16,
          color: BrandColors.error,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            'Non-Compliance Mark issued · approvals frozen',
            style: brandText(
              12.5,
              weight: FontWeight.w600,
              color: BrandColors.error,
            ).copyWith(height: 1.35),
          ),
        ),
      ],
    ),
  );
}
