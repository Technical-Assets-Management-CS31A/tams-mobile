import 'package:flutter/material.dart';

import '../../../../core/theme/brand.dart';
import '../../domain/entities/pending_approval.dart';

/// Shown while staff have frozen my approval rights (FR-2.3, US-06): names
/// the item and student behind each freeze, and what clears it. On
/// Pending Approvals and My Loans (PRD 6.6); My Loans shows the header
/// only.
///
/// In the login screen's flat style: a white card with a red hairline, a
/// lock tile beside the title, one row per freeze with its reason as a
/// pill, and a grey note when declining still works.
class FreezeBanner extends StatelessWidget {
  const FreezeBanner({
    super.key,
    required this.freezes,
    this.canStillDecline = false,
    this.showLoans = true,
  });

  /// Newest first. May be empty when the server sent no details.
  final List<ApprovalFreeze> freezes;

  /// Says that declining still works; true on Pending Approvals.
  final bool canStillDecline;

  /// Lists the loans behind the freeze. False on My Loans, which already
  /// shows those loans under the banner.
  final bool showLoans;

  @override
  Widget build(BuildContext context) {
    final freezes = showLoans ? this.freezes : const <ApprovalFreeze>[];
    return Container(
      key: const Key('freeze-banner'),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: BrandColors.error.withValues(alpha: 0.25)),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Header(),
          if (freezes.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Divider(height: 1, thickness: 1, color: BrandColors.line),
            for (final (i, f) in freezes.indexed) ...[
              if (i > 0)
                const Divider(height: 1, thickness: 1, color: BrandColors.line),
              _FreezeRow(freeze: f),
            ],
          ],
          if (canStillDecline) ...[
            SizedBox(height: freezes.isEmpty ? 14 : 4),
            const _Note('You can still decline requests.'),
          ],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: BrandColors.errorBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.lock_outline_rounded,
            size: 20,
            color: BrandColors.error,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Approvals frozen',
                style: brandText(
                  16,
                  weight: FontWeight.w700,
                  ls: -0.3,
                ).copyWith(height: 1.3),
              ),
              const SizedBox(height: 2),
              Text(
                'Technical staff must lift the freeze before you can '
                'approve.',
                style: brandText(
                  13,
                  color: BrandColors.muted,
                ).copyWith(height: 1.35),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One loan behind the freeze: the item over its code and borrower, with
/// the reason as a pill. Read out as one line by screen readers.
class _FreezeRow extends StatelessWidget {
  const _FreezeRow({required this.freeze});

  final ApprovalFreeze freeze;

  @override
  Widget build(BuildContext context) {
    final f = freeze;
    final name = f.assetName;
    final hasName = name != null && name.isNotEmpty;
    final code = f.assetCode;
    final student = f.studentName;
    final detail = [
      // Without a name, the code is already the title.
      if (hasName && code != null && code.isNotEmpty) code,
      if (student != null && student.isNotEmpty) 'Borrowed by $student',
    ].join(' · ');
    final (color, background) = _reasonColors(f.reason);

    return Semantics(
      label: freezeLine(f),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasName ? name : f.item ?? 'Loan details unavailable',
                    style: brandText(
                      14,
                      weight: FontWeight.w600,
                    ).copyWith(height: 1.35),
                  ),
                  if (detail.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: brandText(
                        13,
                        color: BrandColors.muted,
                      ).copyWith(height: 1.35),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            BrandPill(f.reason.label, color: color, background: background),
          ],
        ),
      ),
    );
  }

  static (Color, Color) _reasonColors(FreezeReason reason) => switch (reason) {
    FreezeReason.overdue ||
    FreezeReason.missing => (BrandColors.error, BrandColors.errorBg),
    FreezeReason.lateArrivalLimit => (
      BrandColors.warning,
      BrandColors.warningBg,
    ),
    FreezeReason.other => (BrandColors.muted, BrandColors.field),
  };
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: BrandColors.field,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 16,
            color: BrandColors.muted,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: brandText(
                13,
                color: BrandColors.muted,
              ).copyWith(height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Overdue: Epson Projector (PRJ-0012), borrowed by Maria Santos".
String freezeLine(ApprovalFreeze f) {
  final student = f.studentName;
  final what = [
    ?f.item,
    if (student != null) 'borrowed by $student',
  ].join(', ');
  return what.isEmpty ? f.reason.label : '${f.reason.label}: $what';
}
