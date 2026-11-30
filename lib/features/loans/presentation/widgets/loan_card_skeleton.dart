import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/brand.dart';
import '../../../../core/widgets/skeleton.dart';

/// A [LoanCard] still loading: the item tile, name, borrower and room, the
/// status pill, then the countdown panel of an open loan, or, when
/// [closed], the line saying when it was checked out and returned. Goes
/// inside a [Skeleton].
class LoanCardSkeleton extends StatelessWidget {
  const LoanCardSkeleton({super.key, this.closed = false});

  /// Loan History, where most loans have ended.
  final bool closed;

  @override
  Widget build(BuildContext context) {
    final detail = brandText(13).copyWith(height: 1.35);
    // A hairline that takes no space, like the real card's shape.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: BrandColors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Bone(width: 44, height: 44, radius: 12),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      BoneText(
                        brandText(
                          16,
                          weight: FontWeight.w600,
                        ).copyWith(height: 1.3),
                        widthFactor: 0.7,
                      ),
                      const SizedBox(height: 2),
                      BoneText(detail, widthFactor: 0.6),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Bone(width: 15, height: 15, radius: 4),
                          const SizedBox(width: 4),
                          Expanded(child: BoneText(detail, widthFactor: 0.5)),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                BonePill(width: closed ? 72 : 88),
              ],
            ),
            if (closed) ...[
              const SizedBox(height: 14),
              const Divider(height: 1, thickness: 1, color: BrandColors.line),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Bone(width: 15, height: 15, radius: 4),
                  const SizedBox(width: 6),
                  Expanded(child: BoneText(detail, widthFactor: 0.8)),
                ],
              ),
            ] else ...[
              const SizedBox(height: 14),
              // The countdown panel, sized by a copy of its content.
              BoneBox(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 20, height: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ' ',
                              style: brandText(
                                15,
                                weight: FontWeight.w700,
                              ).copyWith(height: 1.3),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              ' ',
                              style: brandText(12.5).copyWith(height: 1.35),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
