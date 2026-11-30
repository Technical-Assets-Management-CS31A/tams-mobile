import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/brand.dart';
import '../../../../core/widgets/skeleton.dart';

/// An [AlertTile] still loading: the kind tile, the kind and age, the
/// title, the student and two lines of detail. Goes inside a [Skeleton].
class AlertTileSkeleton extends StatelessWidget {
  const AlertTileSkeleton({super.key});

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
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Bone(width: 44, height: 44, radius: 12),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: BoneText(
                          brandText(12.5, weight: FontWeight.w600),
                          widthFactor: 0.45,
                        ),
                      ),
                      const SizedBox(width: 8),
                      BoneText(brandText(12), width: 48),
                    ],
                  ),
                  const SizedBox(height: 4),
                  BoneText(
                    brandText(
                      15,
                      weight: FontWeight.w600,
                    ).copyWith(height: 1.3),
                    widthFactor: 0.8,
                  ),
                  const SizedBox(height: 2),
                  BoneText(detail, widthFactor: 0.5),
                  const SizedBox(height: 4),
                  BoneText(detail),
                  BoneText(detail, widthFactor: 0.65),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
