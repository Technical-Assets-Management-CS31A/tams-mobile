import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';

/// Asks the user to confirm [title] in a bottom sheet in the brand look
/// (as the audit's Submit sheet): a bold title, a muted [message], then the
/// [confirmLabel] button over Cancel. [destructive] makes the confirm
/// button red. Returns true only if the user confirmed.
Future<bool> showConfirmSheet(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  Key? confirmKey,
  bool destructive = false,
}) async =>
    await showBrandSheet<bool>(
      context,
      (_) => ConfirmSheet(
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        confirmKey: confirmKey,
        destructive: destructive,
      ),
    ) ??
    false;

/// A white bottom sheet with rounded top corners and a drag handle, sized
/// to its content (it scrolls on short screens). It opens over the whole
/// shell, so the bottom nav bar can't switch tabs under it.
Future<T?> showBrandSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      isScrollControlled: true,
      builder: builder,
    );

class ConfirmSheet extends StatelessWidget {
  const ConfirmSheet({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    this.confirmKey,
    this.cancelKey,
    this.confirmIcon,
    this.destructive = false,
    this.extra,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final Key? confirmKey;
  final Key? cancelKey;
  final IconData? confirmIcon;
  final bool destructive;

  /// Shown between the message and the buttons, such as a warning.
  final Widget? extra;

  static ButtonStyle _big(ButtonStyle style) => style.copyWith(
    textStyle: WidgetStatePropertyAll(brandText(16, weight: FontWeight.w600)),
  );

  @override
  Widget build(BuildContext context) {
    final extra = this.extra;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: brandText(22, weight: FontWeight.w700, ls: -0.5)),
          const SizedBox(height: 10),
          Text(
            message,
            style: brandText(
              15,
              color: BrandColors.muted,
            ).copyWith(height: 1.45),
          ),
          if (extra != null) ...[const SizedBox(height: 14), extra],
          const SizedBox(height: 24),
          FilledButton.icon(
            key: confirmKey,
            onPressed: () => Navigator.of(context).pop(true),
            style: _big(
              BrandButtons.primary(height: 54, radius: 14).copyWith(
                backgroundColor: destructive
                    ? const WidgetStatePropertyAll(BrandColors.error)
                    : null,
              ),
            ),
            icon: confirmIcon == null ? null : Icon(confirmIcon, size: 20),
            label: Text(confirmLabel),
          ),
          const SizedBox(height: 10),
          TextButton(
            key: cancelKey,
            onPressed: () => Navigator.of(context).pop(false),
            style: _big(BrandButtons.subtle(height: 54, radius: 14)),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }
}
