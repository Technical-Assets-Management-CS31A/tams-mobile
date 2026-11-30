import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/brand.dart';
import '../../../../core/widgets/skeleton.dart';

/// A [RoomCard] still loading: the room tile, code and name, the roster
/// line, and the download and start buttons side by side. Goes inside a
/// [Skeleton].
class RoomCardSkeleton extends StatelessWidget {
  const RoomCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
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
                        widthFactor: 0.35,
                      ),
                      const SizedBox(height: 2),
                      BoneText(
                        brandText(13).copyWith(height: 1.35),
                        widthFactor: 0.6,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Bone(width: 16, height: 16, radius: 8),
                const SizedBox(width: 6),
                Expanded(child: BoneText(brandText(13), widthFactor: 0.55)),
              ],
            ),
            const SizedBox(height: 14),
            const Row(
              children: [
                // As wide as "Download roster" with its icon.
                BoneButton(width: 150),
                SizedBox(width: 10),
                Expanded(child: BoneButton()),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
