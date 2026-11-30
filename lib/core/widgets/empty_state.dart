import 'package:material_ui/material_ui.dart';

import '../errors/failures.dart';
import '../theme/brand.dart';

/// Centered icon, title and message for a screen with nothing to show yet,
/// in the brand look: a soft blue rounded tile, an Inter title and a muted
/// message.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.tone = EmptyStateTone.neutral,
  });

  final IconData icon;
  final String title;
  final String message;

  /// Optional button under the message, such as "Try again".
  final Widget? action;

  /// Grey for something that went wrong, blue for an empty list.
  final EmptyStateTone tone;

  @override
  Widget build(BuildContext context) {
    final (tile, iconColor) = switch (tone) {
      EmptyStateTone.neutral => (
        BrandColors.primary.withValues(alpha: 0.08),
        BrandColors.primary,
      ),
      EmptyStateTone.problem => (BrandColors.field, BrandColors.muted),
    };

    return Center(
      // Scrollable so the text never overflows on short screens or with
      // large system font sizes.
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: tile,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Icon(icon, size: 32, color: iconColor),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: brandText(17, weight: FontWeight.w700, ls: -0.3),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: brandText(
                  14,
                  color: BrandColors.muted,
                ).copyWith(height: 1.45),
              ),
            ),
            if (action case final action?) ...[
              const SizedBox(height: 20),
              action,
            ],
          ],
        ),
      ),
    );
  }
}

enum EmptyStateTone { neutral, problem }

/// [EmptyState] for a load that failed: [error]'s message if it is a
/// [Failure] (written for users), otherwise a generic one, and a brand
/// Try again button when [onRetry] is given.
class ErrorState extends StatelessWidget {
  const ErrorState({
    super.key,
    required this.title,
    required this.error,
    this.onRetry,
    this.retryLabel = 'Try again',
    this.icon = Icons.cloud_off_outlined,
  });

  final String title;
  final Object? error;
  final VoidCallback? onRetry;
  final String retryLabel;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final onRetry = this.onRetry;
    return EmptyState(
      icon: icon,
      tone: EmptyStateTone.problem,
      title: title,
      message: Failure.messageOf(error),
      action: onRetry == null
          ? null
          : FilledButton(
              onPressed: onRetry,
              style: BrandButtons.primary(),
              child: Text(retryLabel),
            ),
    );
  }
}
