import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../routing/locations.dart';
import '../../../alerts/presentation/controllers/alerts_controller.dart';
import '../../../approvals/presentation/controllers/approvals_controller.dart';
import '../../../audit/presentation/controllers/audit_sync_controller.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../loans/presentation/controllers/loan_detail_provider.dart';
import '../../../notifications/presentation/controllers/live_updates.dart';
import '../widgets/shell_header.dart';
import '../widgets/shell_nav_bar.dart';

/// One bottom-navigation tab. Order matches the shell route's branches.
class ShellTab {
  const ShellTab(this.label, this.subtitle, this.icon, this.selectedIcon);

  final String label;

  /// Shown under the title in the header.
  final String subtitle;
  final IconData icon;
  final IconData selectedIcon;
}

const alertsTab = ShellTab(
  'Alerts',
  'Late, overdue and missing equipment',
  Icons.notifications_none_outlined,
  Icons.notifications,
);

const shellTabs = [
  ShellTab(
    'Approvals',
    'Borrow requests waiting on you',
    Icons.fact_check_outlined,
    Icons.fact_check,
  ),
  ShellTab(
    'My Loans',
    "Equipment you've borrowed",
    Icons.inventory_2_outlined,
    Icons.inventory_2,
  ),
  alertsTab,
  auditTab,
];

const auditTab = ShellTab(
  'Audit',
  'Room inventory checks',
  Icons.qr_code_scanner_outlined,
  Icons.qr_code_scanner,
);

// Branch indexes in [shellTabs].
const _approvals = 0, _loans = 1, _alerts = 2, _audit = 3;

/// The branches [role] sees, in bottom-bar order, its home tab first (see
/// `homeFor`): Instructor gets Approvals, My Loans and Alerts; Lab Custodian
/// and Technical Personnel get Audit and Alerts; Administrator gets all
/// four. Every role has Alerts, even one the app doesn't know.
List<int> visibleTabs(UserRole role) => [
  if (role.canApprove) ...[_approvals, _loans],
  if (role.canAudit && !role.canApprove) _audit,
  _alerts,
  if (role.canAudit && role.canApprove) _audit,
];

/// Signed-in frame: header, the current tab, and the bottom navigation bar.
/// Each tab keeps its own navigation stack and scroll position.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Notices pushed while the app was in the background but never tapped
    // aren't counted yet. Reloading here, not in AlertsScreen, keeps the
    // badge current even when the Alerts tab was never opened.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.read(alertsControllerProvider.notifier).refresh();
        // Statuses and countdowns moved on while the app was away, on My
        // Loans and on any loan detail open.
        ref
          ..invalidate(myLoansProvider)
          ..invalidate(loanDetailProvider);
        // A lifted freeze sends no push, and the banner comes with the
        // pending list; requests pushed but never tapped are missing too.
        ref.invalidate(approvalsControllerProvider);
        ref.read(auditSyncControllerProvider.notifier).syncNow();
        // The OS may have dropped the hub's socket while away.
        ref.read(liveUpdatesProvider).resume();
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// From a tap on the header's profile button until go_router puts the
  /// page on screen, a frame later.
  bool _openingProfile = false;

  /// Ignores a second tap, so a double tap opens one profile. Not reset
  /// when the push's future completes: that never happens when a `go`, such
  /// as a notification tap, replaces the profile instead of popping it.
  void _openProfile() {
    // Covered by the profile, or anything else, even mid-animation.
    if (_openingProfile || !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return;
    }
    _openingProfile = true;
    context.push(profileLocation);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openingProfile = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    final index = navigationShell.currentIndex;
    // Loads Alerts on sign-in, so the badge shows before the tab is opened.
    final unread = ref.watch(
      alertsControllerProvider.select((s) => s.value?.unreadCount ?? 0),
    );

    ref.listen(auditSyncControllerProvider, (_, _) {});
    // Null until the session has loaded.
    final role = ref.watch(authControllerProvider.select((s) => s.value?.role));
    final visible = visibleTabs(role ?? UserRole.unknown);
    // Other roles never get requests, so their list isn't loaded.
    final pending = role?.canApprove ?? false
        ? ref.watch(pendingApprovalCountProvider)
        : 0;
    final selected = visible.indexOf(index);
    // The role changed (the profile screen loads it) and took this tab
    // with it. The router's redirect only runs on navigation, not when the
    // profile is popped, so move to the role's home tab here. Only once the
    // shell is on top again, so the profile doesn't close under the user.
    if (role != null &&
        selected < 0 &&
        (ModalRoute.of(context)?.isCurrent ?? true)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) navigationShell.goBranch(visible.first);
      });
    }

    final tab = shellTabs[index];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Dark status bar icons on the white header.
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: Column(
          children: [
            ShellHeader(
              title: tab.label,
              subtitle: tab.subtitle,
              badge: tab == alertsTab && unread > 0
                  ? '${unread > 99 ? '99+' : unread} unread'
                  : null,
              onProfile: _openProfile,
            ),
            Expanded(
              // The header already sits below the status bar.
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: navigationShell,
              ),
            ),
          ],
        ),
        // The bar needs two tabs; a role with one has nowhere to switch.
        bottomNavigationBar: visible.length < 2
            ? null
            : ShellNavBar(
                selectedIndex: selected < 0 ? 0 : selected,
                onDestinationSelected: (i) => navigationShell.goBranch(
                  visible[i],
                  initialLocation: visible[i] == index,
                ),
                destinations: [
                  for (final i in visible)
                    NavigationDestination(
                      icon: _badged(i, shellTabs[i].icon, unread, pending),
                      selectedIcon: _badged(
                        i,
                        shellTabs[i].selectedIcon,
                        unread,
                        pending,
                      ),
                      label: shellTabs[i].label,
                    ),
                ],
              ),
      ),
    );
  }

  /// The Alerts icon carries the unread count, and the Approvals icon the
  /// requests still waiting on a decision.
  static Widget _badged(int branch, IconData icon, int unread, int pending) {
    final (key, count) = switch (branch) {
      _alerts => (const Key('alerts-badge'), unread),
      _approvals => (const Key('approvals-badge'), pending),
      _ => (null, 0),
    };
    return count == 0
        ? Icon(icon)
        : ShellNavBar.badge(
            key: key,
            label: count > 99 ? '99+' : '$count',
            child: Icon(icon),
          );
  }
}
