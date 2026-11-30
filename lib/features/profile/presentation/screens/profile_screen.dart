import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/theme/brand.dart';
import '../../../../core/widgets/brand_app_bar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../audit/presentation/controllers/audit_providers.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../controllers/profile_provider.dart';
import '../widgets/sign_out_sheet.dart';

/// The signed-in account, opened from the header's profile button, with
/// Sign out at the bottom.
///
/// Loads `GET /auth/me` on each visit. Until it answers, or when it fails,
/// shows the name, email and role saved at sign-in.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _signingOut = false;

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(authControllerProvider).value;
    final state = ref.watch(profileProvider);
    final profile = state.value;
    // Riverpod keeps the last profile when a reload fails, so check the
    // error itself: the banner shows over those details.
    final error = state.hasError ? state.error : null;

    final name = profile?.name ?? saved?.name;
    final email = profile?.email ?? saved?.email ?? '';
    // An unknown role keeps the saved one, as the tabs do.
    final role = switch (profile?.role) {
      final role? when role != UserRole.unknown => role,
      _ => saved?.role ?? UserRole.unknown,
    };
    final employeeNo = profile?.employeeNo;
    // Until the first answer, the employee number (which only the server
    // knows) shows as a placeholder row under the saved details.
    final firstLoad = state.isLoading && profile == null;

    return BrandPage(
      title: 'Profile',
      body: Column(
        children: [
          // Thin, so the saved details underneath stay readable.
          SizedBox(
            height: 2,
            child: state.isLoading && !firstLoad
                ? const LinearProgressIndicator(
                    color: BrandColors.primary,
                    backgroundColor: BrandColors.field,
                  )
                : null,
          ),
          Expanded(
            child: RefreshIndicator(
              color: BrandColors.primary,
              onRefresh: () async {
                ref.invalidate(profileProvider);
                try {
                  await ref.read(profileProvider.future);
                } catch (_) {
                  // The banner shows the error.
                }
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                children: [
                  if (error != null) ...[
                    _LoadError(
                      error: error,
                      onRetry: () => ref.invalidate(profileProvider),
                    ),
                    const SizedBox(height: 20),
                  ],
                  _Identity(
                    name: name,
                    email: email,
                    role: role,
                    eventCoordinator: profile?.isEventCoordinator ?? false,
                  ),
                  const SizedBox(height: 24),
                  _Details(
                    children: [
                      _Detail(
                        icon: Icons.mail_outline,
                        label: 'Email',
                        value: email,
                      ),
                      if (employeeNo != null)
                        _Detail(
                          icon: Icons.badge_outlined,
                          label: 'Employee no.',
                          value: employeeNo,
                        )
                      else if (firstLoad)
                        const Skeleton(
                          key: Key('profile-loading'),
                          child: _DetailSkeleton(),
                        ),
                      _Detail(
                        icon: Icons.verified_user_outlined,
                        label: 'Role',
                        value: role.label,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const Key('profile-sign-out'),
                onPressed: _signingOut ? null : _confirmSignOut,
                style: OutlinedButton.styleFrom(
                  foregroundColor: BrandColors.error,
                  side: const BorderSide(color: BrandColors.line),
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: _signingOut
                    ? const SizedBox.square(
                        key: Key('signing-out'),
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.logout_rounded, size: 20),
                label: Text(_signingOut ? 'Signing out…' : 'Sign out'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmSignOut() async {
    final email = ref.read(authControllerProvider).value?.email;
    final unsynced = await _unsyncedScans();
    if (!mounted) return;
    final confirmed = await showSignOutSheet(
      context,
      email: email,
      unsyncedScans: unsynced,
    );
    if (!confirmed || !mounted) return;
    // Telling the backend first can take a few seconds on a slow network.
    setState(() => _signingOut = true);
    try {
      // Router redirect sends us to /login once state is null.
      await ref.read(authControllerProvider.notifier).logout();
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  Future<int> _unsyncedScans() async {
    if (ref.read(auditUserIdProvider) == null) return 0;
    try {
      final store = await ref.read(auditStoreProvider.future);
      return await store.unsyncedCount();
    } catch (_) {
      return 0;
    }
  }
}

class _Identity extends StatelessWidget {
  const _Identity({
    required this.name,
    required this.email,
    required this.role,
    required this.eventCoordinator,
  });

  final String? name;
  final String email;
  final UserRole role;
  final bool eventCoordinator;

  @override
  Widget build(BuildContext context) {
    final name = this.name;

    return Column(
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: BrandColors.primary.withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.person_outline,
            size: 36,
            color: BrandColors.primary,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          name ?? email,
          textAlign: TextAlign.center,
          style: brandText(22, weight: FontWeight.w700, ls: -0.5),
        ),
        const SizedBox(height: 4),
        Text(
          role.label,
          textAlign: TextAlign.center,
          style: brandText(14, color: BrandColors.muted),
        ),
        if (eventCoordinator) ...[
          const SizedBox(height: 10),
          Container(
            key: const Key('event-coordinator'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: BrandColors.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              'Event coordinator',
              style: brandText(
                12,
                weight: FontWeight.w600,
                color: BrandColors.primary,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: BrandColors.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0) const Divider(height: 1, color: BrandColors.line),
            child,
          ],
        ],
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Icon(icon, size: 20, color: BrandColors.muted),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: brandText(12, color: BrandColors.muted)),
                const SizedBox(height: 2),
                Text(value, style: brandText(15, weight: FontWeight.w600)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A [_Detail] still loading: its icon, label and value.
class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          const Bone(width: 20, height: 20, radius: 6),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BoneText(brandText(12), widthFactor: 0.3),
                const SizedBox(height: 2),
                BoneText(
                  brandText(15, weight: FontWeight.w600),
                  widthFactor: 0.45,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The latest details couldn't load; the last ones we have show underneath.
class _LoadError extends StatelessWidget {
  const _LoadError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final message = Failure.messageOf(error);

    return Container(
      key: const Key('profile-load-error'),
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      decoration: BoxDecoration(
        color: BrandColors.warningBg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_outlined, color: BrandColors.warning),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              "Couldn't load your latest details, so these may be out of "
              'date. $message',
              style: brandText(13, color: BrandColors.warning),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            style: BrandButtons.inline(BrandColors.warning),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}
