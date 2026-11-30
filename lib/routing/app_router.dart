import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/alerts/presentation/screens/alerts_screen.dart';
import '../features/approvals/presentation/screens/approval_request_screen.dart';
import '../features/approvals/presentation/screens/approvals_screen.dart';
import '../features/audit/presentation/screens/audit_screen.dart';
import '../features/audit/presentation/screens/audit_summary_screen.dart';
import '../features/audit/presentation/screens/room_audits_screen.dart';
import '../features/audit/presentation/screens/scanner_screen.dart';
import '../features/auth/domain/entities/user_role.dart';
import '../features/auth/presentation/controllers/auth_controller.dart';
import '../core/theme/brand.dart';
import '../core/widgets/brand_app_bar.dart';
import '../core/widgets/empty_state.dart';
import '../features/auth/presentation/screens/login_screen.dart';
import '../features/loans/presentation/screens/loan_detail_screen.dart';
import '../features/loans/presentation/screens/loan_history_screen.dart';
import '../features/loans/presentation/screens/my_loans_screen.dart';
import '../features/profile/presentation/screens/profile_screen.dart';
import '../features/shell/presentation/screens/app_shell.dart';
import '../features/splash/presentation/controllers/app_ready_provider.dart';
import '../features/splash/presentation/screens/splash_screen.dart';
import 'locations.dart';
import 'pending_location.dart';

/// Where instructors and admins land: the first tab of the shell.
const homeLocation = '/approvals';

const auditLocation = '/audit';

const alertsLocation = '/alerts';

/// The role's first tab (see `visibleTabs`): Approvals for those who
/// approve, else Audit for those who audit, else Alerts, which every role
/// has.
String homeFor(UserRole role) => role.canApprove
    ? homeLocation
    : role.canAudit
    ? auditLocation
    : alertsLocation;

bool _isUnder(String location, String root) =>
    location == root || location.startsWith('$root/');

bool isAuditLocation(String location) => _isUnder(location, auditLocation);

/// False for a tab [role] doesn't have, or a screen inside one.
bool canOpen(UserRole role, String location) {
  if (isAuditLocation(location)) return role.canAudit;
  if (_isUnder(location, homeLocation) ||
      _isUnder(location, approvalRequestRoot) ||
      _isUnder(location, '/loans')) {
    return role.canApprove;
  }
  return true;
}

/// Where to send the user for [location], or null to stay there.
/// Everyone sees /splash until the app is [ready]. After that, signed-out
/// users can only see /login and signed-in users never see it: they go to
/// [pending] (see [PendingLocation]) if [role] can open it, else home.
String? authRedirect({
  required bool ready,
  required bool loggedIn,
  required String location,
  UserRole role = UserRole.unknown,
  String? pending,
}) {
  if (!ready) return location == '/splash' ? null : '/splash';
  final atLogin = location == '/login';
  if (!loggedIn && !atLogin) return '/login';
  if (!loggedIn) return null;
  if (atLogin || location == '/' || location == '/splash') {
    return pending != null && canOpen(role, pending) ? pending : homeFor(role);
  }
  // Also after a role change on the profile screen, or a push for a tab
  // this role doesn't have.
  if (!canOpen(role, location)) return homeFor(role);
  return null;
}

/// Fades between screens. Login and the tabs replace each other rather than
/// stacking, so a forward slide would look wrong.
Page<void> _fade(GoRouterState state, Widget child) => CustomTransitionPage(
  key: state.pageKey,
  child: child,
  transitionsBuilder: (_, animation, _, child) =>
      FadeTransition(opacity: animation, child: child),
);

final routerProvider = Provider<GoRouter>((ref) {
  // Tells go_router to re-run `redirect` whenever auth or ready changes.
  final refresh = ValueNotifier<int>(0);
  ref.listen(authControllerProvider, (_, _) => refresh.value++);
  ref.listen(appReadyProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  final rootNavigatorKey = GlobalKey<NavigatorState>();

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/splash',
    refreshListenable: refresh,
    // go_router's own error page shows the raw exception.
    errorBuilder: (_, _) => const NotFoundScreen(),
    redirect: (context, state) {
      final user = ref.read(authControllerProvider).value;
      final ready = ref.read(appReadyProvider).hasValue;
      final pending = ref.read(pendingLocationProvider);
      // Only set while on /splash or /login, so this redirect is the one
      // leaving them: it opens the pending screen, or drops it when the role
      // can't. Cleared after the redirect, which may run during a build.
      if (pending != null && ready && user != null) {
        scheduleMicrotask(ref.read(pendingLocationProvider.notifier).clear);
      }
      return authRedirect(
        ready: ready,
        loggedIn: user != null,
        location: state.matchedLocation,
        role: user?.role ?? UserRole.unknown,
        pending: pending,
      );
    },
    routes: [
      // Never shown: authRedirect sends "/" to the tabs or /login. Registered
      // so links to "/" (e.g. go_router's error page button) resolve.
      GoRoute(path: '/', redirect: (_, _) => '/login'),
      GoRoute(path: '/splash', builder: (_, _) => const SplashScreen()),
      GoRoute(
        path: '/login',
        pageBuilder: (_, state) => _fade(state, const LoginScreen()),
      ),
      shellRoute(rootNavigatorKey: rootNavigatorKey),
      profileRoute,
      approvalRequestRoute,
    ],
  );
});

/// The signed-in tabs. Each branch keeps its own stack, so switching tabs
/// doesn't lose where you were. Branch order must match [shellTabs].
///
/// Screens opened from a tab, such as a loan from Alerts (see
/// [alertLoanLocation]), cover the whole shell with their own app bar when
/// [rootNavigatorKey] is the router's navigator key. Without it they open
/// inside the tab.
StatefulShellRoute shellRoute({GlobalKey<NavigatorState>? rootNavigatorKey}) =>
    StatefulShellRoute.indexedStack(
      pageBuilder: (_, state, navigationShell) =>
          _fade(state, AppShell(navigationShell: navigationShell)),
      branches: [
        _tab('/approvals', const ApprovalsScreen()),
        _tab(
          '/loans',
          const MyLoansScreen(),
          routes: [
            // Before ':loanId', which would otherwise match "history".
            GoRoute(
              path: 'history',
              parentNavigatorKey: rootNavigatorKey,
              builder: (_, _) => const LoanHistoryScreen(),
            ),
            GoRoute(
              path: ':loanId',
              parentNavigatorKey: rootNavigatorKey,
              builder: (_, state) =>
                  LoanDetailScreen(loanId: state.pathParameters['loanId']!),
            ),
          ],
        ),
        _tab(
          alertsLocation,
          const AlertsScreen(),
          routes: [
            GoRoute(
              path: 'loans/:loanId',
              parentNavigatorKey: rootNavigatorKey,
              builder: (_, state) =>
                  LoanDetailScreen(loanId: state.pathParameters['loanId']!),
            ),
          ],
        ),
        _tab(
          auditLocation,
          const AuditScreen(),
          routes: [
            GoRoute(
              path: 'rooms/:roomId',
              parentNavigatorKey: rootNavigatorKey,
              builder: (_, state) =>
                  RoomAuditsScreen(roomId: state.pathParameters['roomId']!),
            ),
            GoRoute(
              path: 'scan/:localId',
              parentNavigatorKey: rootNavigatorKey,
              builder: (_, state) =>
                  ScannerScreen(localAuditId: state.pathParameters['localId']!),
            ),
            GoRoute(
              path: 'summary/:localId',
              parentNavigatorKey: rootNavigatorKey,
              builder: (_, state) => AuditSummaryScreen(
                localAuditId: state.pathParameters['localId']!,
              ),
            ),
          ],
        ),
      ],
    );

/// Pushed from the shell header, so back returns to the tab it came from.
final profileRoute = GoRoute(
  path: profileLocation,
  builder: (_, _) => const ProfileScreen(),
);

/// A borrow request over the whole screen, tabs and all. It slides up like
/// an incoming call, since it interrupts whatever the user was doing.
final approvalRequestRoute = GoRoute(
  path: '$approvalRequestRoot/:sessionId',
  pageBuilder: (_, state) => CustomTransitionPage(
    key: state.pageKey,
    child: ApprovalRequestScreen(sessionId: state.pathParameters['sessionId']!),
    transitionsBuilder: (_, animation, _, child) => SlideTransition(
      position: Tween(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
      child: child,
    ),
  ),
);

StatefulShellBranch _tab(
  String path,
  Widget screen, {
  List<RouteBase> routes = const [],
}) => StatefulShellBranch(
  routes: [
    // No transition: the bottom bar stays put and only the body swaps.
    GoRoute(
      path: path,
      pageBuilder: (_, _) => NoTransitionPage(child: screen),
      routes: routes,
    ),
  ],
);

/// Shown for a link to a screen that doesn't exist, such as an old
/// notification's, instead of go_router's technical error page.
class NotFoundScreen extends StatelessWidget {
  const NotFoundScreen({super.key});

  @override
  Widget build(BuildContext context) => BrandPage(
    title: 'Page not found',
    body: EmptyState(
      icon: Icons.explore_off_outlined,
      tone: EmptyStateTone.problem,
      title: "This page isn't available",
      message: 'The link may be out of date. Head back to TAMS to carry on.',
      action: FilledButton(
        key: const Key('not-found-home'),
        // "/" redirects to the role's first tab, or to sign-in.
        onPressed: () => GoRouter.of(context).go('/'),
        style: BrandButtons.primary(),
        child: const Text('Go to home'),
      ),
    ),
  );
}
