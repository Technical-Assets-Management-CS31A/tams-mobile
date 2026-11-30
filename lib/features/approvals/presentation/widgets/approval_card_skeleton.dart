import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/skeleton.dart';

/// An [ApprovalCard] still loading: the time bar, photo, name and
/// countdown, the item row, and Decline and Approve, in the same places.
/// Goes inside a [Skeleton].
class ApprovalCardSkeleton extends StatelessWidget {
  const ApprovalCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card.outlined(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Bone(height: 4, radius: 0),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Bone.circle(48),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          BoneText(text.titleSmall, widthFactor: 0.6),
                          BoneText(text.bodySmall, widthFactor: 0.45),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    // The timer icon and "1:42 left".
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Bone(width: 16, height: 16, radius: 8),
                        const SizedBox(width: 4),
                        BoneText(text.labelMedium, width: 52),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Bone(width: 18, height: 18, radius: 4),
                    const SizedBox(width: 8),
                    Expanded(
                      child: BoneText(text.bodyMedium, widthFactor: 0.55),
                    ),
                    BoneText(text.bodySmall, width: 64),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    // Decline is a text button: just its label.
                    SizedBox(
                      height: kMinInteractiveDimension,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Center(
                          child: BoneText(text.labelLarge, width: 52),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const BoneButton(width: 104, height: 40, radius: 20),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
