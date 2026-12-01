import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/brand.dart';
import '../../../approvals/domain/entities/awaiting_confirm.dart';
import '../../../approvals/domain/entities/pending_approval.dart';
import 'loan_card.dart';

/// A My Loans row for a request I approved that the student hasn't
/// confirmed yet. Looks like a [LoanCard], but there's no loan to open and
/// no due time until they confirm.
class AwaitingConfirmCard extends StatelessWidget {
  const AwaitingConfirmCard({super.key, required this.request});

  final AwaitingConfirm request;

  @override
  Widget build(BuildContext context) {
    final items = request.items;
    final who = [
      if (items.length == 1) items.single.assetCode,
      ?request.studentName,
    ].where((s) => s.isNotEmpty).join(' · ');
    final classLength = request.classLength;

    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: BrandColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LoanCardHeader(
              title: items.map((i) => i.name).join(', '),
              who: who,
              room: request.room?.label,
              color: BrandColors.primary,
              status: const BrandPill('Ongoing'),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: BrandColors.primary.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.hourglass_top_rounded,
                    size: 20,
                    color: BrandColors.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Waiting for the student to confirm',
                          style: brandText(
                            15,
                            weight: FontWeight.w700,
                            color: BrandColors.primary,
                            ls: -0.2,
                          ).copyWith(height: 1.3),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          [
                            'At the counter kiosk',
                            if (classLength != null)
                              '${formatClassLength(classLength)} class',
                          ].join(' · '),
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
            ),
          ],
        ),
      ),
    );
  }
}
