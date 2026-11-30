import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/brand.dart';

/// Bottom bar of the signed-in shell, matching the header: white with a
/// hairline border, Inter labels, and the selected tab in brand blue on a
/// rounded tint like the header's profile button.
class ShellNavBar extends StatelessWidget {
  const ShellNavBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final List<Widget> destinations;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      // A visible top line and a soft upward shadow, so the bar reads as
      // separate from the white screens above it.
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(top: BorderSide(color: Color(0xFFD1D5DB))),
        boxShadow: [
          BoxShadow(
            color: BrandColors.ink.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: NavigationBarTheme(
        data: NavigationBarThemeData(
          height: 68,
          // Transparent so the box's white and top line show; an opaque
          // bar would paint over the line.
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          shadowColor: Colors.transparent,
          elevation: 0,
          indicatorColor: BrandColors.primary.withValues(alpha: 0.1),
          indicatorShape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          overlayColor: WidgetStatePropertyAll(
            BrandColors.primary.withValues(alpha: 0.06),
          ),
          iconTheme: WidgetStateProperty.resolveWith(
            (states) => IconThemeData(
              size: 24,
              color: states.contains(WidgetState.selected)
                  ? BrandColors.primary
                  : BrandColors.muted,
            ),
          ),
          labelTextStyle: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? brandText(
                    12,
                    weight: FontWeight.w600,
                    color: BrandColors.primary,
                  )
                : brandText(
                    12,
                    weight: FontWeight.w500,
                    color: BrandColors.muted,
                  ),
          ),
        ),
        child: NavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: onDestinationSelected,
          destinations: destinations,
        ),
      ),
    );
  }

  /// Unread count on a tab's icon, in the brand's error red.
  static Widget badge({
    Key? key,
    required String label,
    required Widget child,
  }) => Badge(
    key: key,
    backgroundColor: BrandColors.error,
    textColor: Colors.white,
    textStyle: brandText(10, weight: FontWeight.w600, color: Colors.white),
    label: Text(label),
    child: child,
  );
}
