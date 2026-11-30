import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';

/// A placeholder for content that is still loading, shaped like the
/// screen it stands in for. Its [Bone]s pulse together between the brand's
/// field and hairline greys, or hold still when the user has turned
/// animations off.
///
/// Read out as [label] to screen readers; the bones themselves are hidden.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, required this.child, this.label = 'Loading'});

  final Widget child;
  final String label;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final _curve = CurvedAnimation(parent: _pulse, curve: Curves.easeInOut);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _pulse.value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    container: true,
    child: ExcludeSemantics(
      child: _SkeletonScope(pulse: _curve, child: widget.child),
    ),
  );
}

class _SkeletonScope extends InheritedWidget {
  const _SkeletonScope({required this.pulse, required super.child});

  final Animation<double> pulse;

  @override
  bool updateShouldNotify(_SkeletonScope old) => old.pulse != pulse;
}

/// A grey rounded shape standing in for an icon, a photo or a button.
/// Without a size it fills what its parent gives it.
class Bone extends StatelessWidget {
  const Bone({super.key, this.width, this.height, this.radius = 6})
    : circle = false;

  /// A circle [size] across, such as for an avatar.
  const Bone.circle(double size, {super.key})
    : width = size,
      height = size,
      radius = 0,
      circle = true;

  final double? width;
  final double? height;
  final double radius;
  final bool circle;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: CustomPaint(painter: _painter(context, radius, circle: circle)),
  );
}

/// One line of text in [style], as tall as the real line would be (text
/// scaling included) with a bar the height of its letters in the middle.
///
/// Give a [width], or a [widthFactor] of the width the parent allows.
class BoneText extends StatelessWidget {
  const BoneText(this.style, {super.key, this.width, this.widthFactor})
    : assert(width == null || widthFactor == null);

  final TextStyle? style;
  final double? width;
  final double? widthFactor;

  @override
  Widget build(BuildContext context) {
    final size = style?.fontSize ?? DefaultTextStyle.of(context).style.fontSize;
    final bar = MediaQuery.textScalerOf(context).scale(size ?? 14) * 0.72;
    final line = Stack(
      children: [
        // Sets the height: one line of real text, never painted.
        Opacity(opacity: 0, child: Text(' ', style: style, maxLines: 1)),
        Positioned.fill(
          child: Center(
            child: Bone(height: bar, width: double.infinity, radius: 4),
          ),
        ),
      ],
    );
    final factor = widthFactor;
    if (factor != null) {
      return FractionallySizedBox(
        widthFactor: factor,
        alignment: AlignmentDirectional.centerStart,
        child: line,
      );
    }
    return SizedBox(width: width ?? double.infinity, child: line);
  }
}

/// A bone exactly the size of [child], which is laid out but not painted.
/// Lets a placeholder copy the real widget's padding and text sizes, such
/// as a pill or a tinted panel.
class BoneBox extends StatelessWidget {
  const BoneBox({super.key, required this.child, this.radius = 12});

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _painter(context, radius),
    child: Opacity(opacity: 0, child: child),
  );
}

/// A [BrandPill] about [width] wide.
class BonePill extends StatelessWidget {
  const BonePill({super.key, required this.width});

  final double width;

  @override
  Widget build(BuildContext context) => BoneBox(
    radius: 999,
    child: Container(
      width: width,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(' ', style: brandText(12, weight: FontWeight.w600)),
    ),
  );
}

/// A button's face, [height] tall, in a row as tall as the real button's
/// tap target, so the layout around it doesn't move when it loads.
class BoneButton extends StatelessWidget {
  const BoneButton({super.key, this.width, this.height = 44, this.radius = 12});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final padded =
        Theme.of(context).materialTapTargetSize == MaterialTapTargetSize.padded;
    final row = padded && height < kMinInteractiveDimension
        ? kMinInteractiveDimension
        : height;
    return SizedBox(
      width: width,
      height: row,
      // Center loosens the width, so a Bone without one would paint
      // nothing: fill the row instead.
      child: Center(
        child: Bone(
          width: width ?? double.infinity,
          height: height,
          radius: radius,
        ),
      ),
    );
  }
}

/// [count] copies of [item] down a list that doesn't scroll, cut off at
/// the bottom of the screen, spaced and padded like the real list.
class SkeletonList extends StatelessWidget {
  const SkeletonList({
    super.key,
    required this.item,
    required this.padding,
    required this.spacing,
    this.count = 6,
  });

  final Widget item;
  final EdgeInsetsGeometry padding;
  final double spacing;
  final int count;

  @override
  Widget build(BuildContext context) => Skeleton(
    child: ListView.separated(
      key: const Key('skeleton-list'),
      primary: false,
      physics: const NeverScrollableScrollPhysics(),
      padding: padding,
      itemCount: count,
      separatorBuilder: (_, _) => SizedBox(height: spacing),
      itemBuilder: (_, _) => item,
    ),
  );
}

/// Bone grey, between [BrandColors.field] and [BrandColors.line].
const _light = BrandColors.field;
const _dark = BrandColors.line;

_BonePainter _painter(
  BuildContext context,
  double radius, {
  bool circle = false,
}) {
  final scope = context.dependOnInheritedWidgetOfExactType<_SkeletonScope>();
  return _BonePainter(scope?.pulse, radius: radius, circle: circle);
}

/// Paints the bone, repainting on each tick of [pulse] without rebuilding.
class _BonePainter extends CustomPainter {
  _BonePainter(this.pulse, {required this.radius, required this.circle})
    : super(repaint: pulse);

  final Animation<double>? pulse;
  final double radius;
  final bool circle;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Color.lerp(_light, _dark, pulse?.value ?? 0.5)!;
    if (circle) {
      canvas.drawOval(Offset.zero & size, paint);
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BonePainter old) =>
      old.pulse != pulse || old.radius != radius || old.circle != circle;
}
