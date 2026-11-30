import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/brand.dart';
import '../../../../core/widgets/confirm_sheet.dart';

/// Asks the user to confirm before signing out, so a stray tap on the
/// profile's button doesn't end the session. Returns true only if they
/// confirmed.
Future<bool> showSignOutSheet(
  BuildContext context, {
  String? email,
  int unsyncedScans = 0,
}) async =>
    await showBrandSheet<bool>(
      context,
      (_) => SignOutSheet(email: email, unsyncedScans: unsyncedScans),
    ) ??
    false;

class SignOutSheet extends StatelessWidget {
  const SignOutSheet({super.key, this.email, this.unsyncedScans = 0});

  /// Shown so the user can see which account they're leaving.
  final String? email;

  final int unsyncedScans;

  @override
  Widget build(BuildContext context) {
    final email = this.email;

    return ConfirmSheet(
      title: 'Sign out?',
      message: email == null || email.isEmpty
          ? "You'll need to sign in again to use TAMS on this device."
          : "You're signed in as $email. You'll need to sign in again "
                'to use TAMS on this device.',
      confirmLabel: 'Sign out',
      confirmIcon: Icons.logout_rounded,
      confirmKey: const Key('sign-out-confirm'),
      cancelKey: const Key('sign-out-cancel'),
      destructive: true,
      extra: unsyncedScans == 0
          ? null
          : Container(
              key: const Key('sign-out-unsynced'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: BrandColors.warningBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.cloud_upload_outlined,
                    size: 20,
                    color: BrandColors.warning,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      unsyncedScans == 1
                          ? "1 audit scan hasn't synced yet. It stays on this "
                                'phone and syncs the next time you sign in.'
                          : "$unsyncedScans audit scans haven't synced yet. "
                                'They stay on this phone and sync the next '
                                'time you sign in.',
                      style: brandText(
                        13,
                        color: BrandColors.warning,
                      ).copyWith(height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
