import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tams_mobile/core/network/token_provider.dart';
import 'package:tams_mobile/features/audit/data/datasources/audit_local_datasource.dart';
import 'package:tams_mobile/features/audit/data/local/audit_database.dart';
import 'package:tams_mobile/features/alerts/presentation/controllers/alerts_controller.dart';
import 'package:tams_mobile/features/approvals/presentation/controllers/approvals_controller.dart';
import 'package:tams_mobile/features/auth/domain/entities/user.dart';
import 'package:tams_mobile/features/auth/domain/entities/user_role.dart';
import 'package:tams_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:tams_mobile/features/loans/presentation/controllers/loan_detail_provider.dart';
import 'package:tams_mobile/features/loans/presentation/screens/loan_detail_screen.dart';
import 'package:tams_mobile/features/loans/presentation/screens/loan_history_screen.dart';
import 'package:tams_mobile/features/shell/presentation/widgets/shell_header.dart';
import 'package:tams_mobile/routing/app_router.dart';

import '../../helpers/audit_fixtures.dart';
import '../../helpers/audit_overrides.dart';
import '../../helpers/fake_alerts_repository.dart';
import '../../helpers/fake_audit_repository.dart';
import '../../helpers/fake_approvals_repository.dart';
import '../../helpers/fake_loans_repository.dart';

/// Signed in as a known user; records sign-outs instead of touching storage.
class _FakeAuth extends AuthController {
  /// Admin by default: the only role with all four tabs.
  _FakeAuth([this.role = UserRole.admin]);

  final UserRole role;
  int logouts = 0;

  /// When set, [logout] stays in flight until it completes.
  Completer<void>? hold;

  @override
  Future<User?> build() async => User(
    email: 'teacher@school.edu',
    token: 'test-token',
    id: 'user-1',
    role: role,
  );

  @override
  Future<void> logout() async {
    logouts++;
    await hold?.future;
  }
}

Future<GoRouter> _pumpShell(
  WidgetTester tester, {
  FakeAlertsRepository? alerts,
  FakeApprovalsRepository? approvals,
  FakeLoansRepository? loans,
  _FakeAuth? auth,
  AuditDatabase? database,
  FakeAuditRepository? server,
  String initialLocation = homeLocation,
}) async {
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [shellRoute()],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      // No pending requests, so every tab shows its empty state.
      overrides: [
        approvalsRepositoryProvider.overrideWithValue(
          approvals ?? FakeApprovalsRepository(),
        ),
        alertsRepositoryProvider.overrideWithValue(
          alerts ?? FakeAlertsRepository(),
        ),
        loansRepositoryProvider.overrideWithValue(
          loans ?? FakeLoansRepository(),
        ),
        authTokenProvider.overrideWith(SignedInToken.new),
        authControllerProvider.overrideWith(() => auth ?? _FakeAuth()),
        ...auditOverrides(
          server: server ?? (FakeAuditRepository()..roomList.clear()),
          database: database,
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

/// The bottom bar's tab labels, left to right.
List<String> _barLabels(WidgetTester tester) => [
  for (final d in tester.widgetList<NavigationDestination>(
    find.byType(NavigationDestination),
  ))
    d.label,
];

void main() {
  testWidgets('History on My Loans opens Loan History, not a loan', (
    tester,
  ) async {
    final router = await _pumpShell(tester);
    router.go('/loans');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('loan-history')));
    await tester.pumpAndSettle();

    expect(find.byType(LoanHistoryScreen), findsOneWidget);
    expect(find.byType(LoanDetailScreen), findsNothing);
  });

  testWidgets('opens on Approvals with its empty state', (tester) async {
    await _pumpShell(tester);

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.text('No pending approvals'), findsOneWidget);
    expect(find.byTooltip('Sign out'), findsOneWidget);
  });

  group('tabs by role', () {
    for (final (role, tabs) in [
      (UserRole.admin, ['Approvals', 'My Loans', 'Alerts', 'Audit']),
      (UserRole.instructor, ['Approvals', 'My Loans', 'Alerts']),
      (UserRole.custodian, ['Audit', 'Alerts']),
      (UserRole.techStaff, ['Audit', 'Alerts']),
    ]) {
      testWidgets('${role.label} sees ${tabs.join(', ')}', (tester) async {
        await _pumpShell(
          tester,
          auth: _FakeAuth(role),
          initialLocation: homeFor(role),
        );

        expect(_barLabels(tester), tabs);
        expect(
          find.descendant(
            of: find.byType(ShellHeader),
            matching: find.text(tabs.first),
          ),
          findsOneWidget,
          reason: 'opens on the home tab',
        );
      });
    }

    testWidgets('an unknown role gets Alerts alone, with no bottom bar', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        auth: _FakeAuth(UserRole.unknown),
        initialLocation: homeFor(UserRole.unknown),
      );

      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text("You're all caught up"), findsOneWidget);
    });
  });

  testWidgets('the Alerts tab shows the unread count', (tester) async {
    await _pumpShell(
      tester,
      alerts: FakeAlertsRepository([
        alert('a'),
        alert('b'),
        alert('c', read: true),
      ]),
    );
    final badge = find.byKey(const Key('alerts-badge'));
    expect(badge, findsOneWidget);
    expect(
      find.descendant(of: badge, matching: find.text('2')),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Alerts'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(ShellHeader),
        matching: find.text('2 unread'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('coming back to the app updates the badge without opening '
      'Alerts', (tester) async {
    final alerts = FakeAlertsRepository([alert('a')]);
    await _pumpShell(tester, alerts: alerts);
    final badge = find.byKey(const Key('alerts-badge'));
    expect(find.descendant(of: badge, matching: find.text('1')), findsOne);

    // A notice pushed in the background, never tapped.
    alerts.alerts = [alert('a'), alert('b')];
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.text('No pending approvals'), findsOneWidget, reason: 'tab');
    expect(find.descendant(of: badge, matching: find.text('2')), findsOne);
  });

  testWidgets('coming back to the app reloads Pending Approvals and the '
      'freezes', (tester) async {
    final approvals = FakeApprovalsRepository();
    await _pumpShell(tester, approvals: approvals);
    expect(approvals.pendingCalls, 1);

    // A freeze lifted while away sends no push.
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(approvals.pendingCalls, 2);
  });

  testWidgets('coming back to the app reloads the loan detail on screen', (
    tester,
  ) async {
    final loans = FakeLoansRepository([
      openLoan('a', dueAt: DateTime.now().add(const Duration(hours: 1))),
    ]);
    final router = await _pumpShell(tester, loans: loans);
    router.go('/loans/a');
    await tester.pumpAndSettle();
    expect(loans.detailCalls, ['a']);

    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(loans.detailCalls, ['a', 'a']);
  });

  testWidgets('no badge when everything is read', (tester) async {
    await _pumpShell(tester);
    expect(find.byKey(const Key('alerts-badge')), findsNothing);
  });

  testWidgets('each tab shows its own title and empty state', (tester) async {
    final router = await _pumpShell(tester);

    const cases = [
      ('My Loans', '/loans', 'No active loans'),
      ('Alerts', '/alerts', "You're all caught up"),
      ('Audit', '/audit', 'No rooms yet'),
      ('Approvals', '/approvals', 'No pending approvals'),
    ];
    for (final (label, path, emptyTitle) in cases) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        router.routeInformationProvider.value.uri.path,
        path,
        reason: label,
      );
      expect(
        find.descendant(
          of: find.byType(ShellHeader),
          matching: find.text(label),
        ),
        findsOneWidget,
        reason: label,
      );
      expect(find.text(emptyTitle), findsOneWidget, reason: label);
    }
  });

  group('sign out', () {
    Future<_FakeAuth> openSheet(WidgetTester tester) async {
      final auth = _FakeAuth();
      await _pumpShell(tester, auth: auth);
      // In the app the router's redirect has already loaded the user.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      );
      await container.read(authControllerProvider.future);
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();
      return auth;
    }

    testWidgets('asks first instead of signing out on tap', (tester) async {
      final auth = await openSheet(tester);

      expect(find.text('Sign out?'), findsOneWidget);
      expect(find.textContaining('teacher@school.edu'), findsOneWidget);
      expect(auth.logouts, 0);
    });

    testWidgets('Cancel keeps the user signed in', (tester) async {
      final auth = await openSheet(tester);
      await tester.tap(find.byKey(const Key('sign-out-cancel')));
      await tester.pumpAndSettle();

      expect(find.text('Sign out?'), findsNothing);
      expect(auth.logouts, 0);
    });

    testWidgets('dismissing the sheet keeps the user signed in', (
      tester,
    ) async {
      final auth = await openSheet(tester);
      await tester.tapAt(const Offset(20, 20)); // the scrim
      await tester.pumpAndSettle();

      expect(find.text('Sign out?'), findsNothing);
      expect(auth.logouts, 0);
    });

    testWidgets('warns when audit scans have not synced', (tester) async {
      final database = await memoryAuditDatabase();
      final store = AuditLocalDataSource(database, userId: 'user-1');
      await store.insertAudit(openAudit());
      await store.addScan(scan('s-1'));
      await store.addScan(scan('s-2', value: assetB, assetId: assetB));
      final auth = _FakeAuth();
      await _pumpShell(
        tester,
        auth: auth,
        database: database,
        server: FakeAuditRepository()..offline = true,
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      );
      await container.read(authControllerProvider.future);

      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('sign-out-unsynced')), findsOneWidget);
      expect(find.textContaining("2 audit scans haven't synced"), findsOne);
    });

    testWidgets('no warning when everything synced', (tester) async {
      await openSheet(tester);

      expect(find.byKey(const Key('sign-out-unsynced')), findsNothing);
    });

    testWidgets('confirming signs out', (tester) async {
      final auth = await openSheet(tester);
      await tester.tap(find.byKey(const Key('sign-out-confirm')));
      await tester.pumpAndSettle();

      expect(auth.logouts, 1);
    });

    testWidgets('shows progress and ignores taps while signing out', (
      tester,
    ) async {
      final auth = await openSheet(tester);
      auth.hold = Completer<void>();
      await tester.tap(find.byKey(const Key('sign-out-confirm')));
      // The spinner never settles; give the sheet time to close.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byKey(const Key('signing-out')), findsOneWidget);
      await tester.tap(find.byTooltip('Sign out'), warnIfMissed: false);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Sign out?'), findsNothing);
      expect(auth.logouts, 1);

      auth.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('signing-out')), findsNothing);
    });
  });
}
