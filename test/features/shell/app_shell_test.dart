import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tams_mobile/core/network/token_provider.dart';
import 'package:tams_mobile/core/utils/clock.dart';
import 'package:tams_mobile/core/widgets/confirm_sheet.dart';
import 'package:tams_mobile/features/audit/data/datasources/audit_local_datasource.dart';
import 'package:tams_mobile/features/audit/data/local/audit_database.dart';
import 'package:tams_mobile/features/alerts/presentation/controllers/alerts_controller.dart';
import 'package:tams_mobile/features/approvals/domain/entities/pending_approval.dart';
import 'package:tams_mobile/features/approvals/presentation/controllers/approvals_controller.dart';
import 'package:tams_mobile/features/auth/domain/entities/user.dart';
import 'package:tams_mobile/features/auth/domain/entities/user_role.dart';
import 'package:tams_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:tams_mobile/features/loans/presentation/controllers/loan_detail_provider.dart';
import 'package:tams_mobile/features/loans/presentation/screens/loan_detail_screen.dart';
import 'package:tams_mobile/features/loans/presentation/screens/loan_history_screen.dart';
import 'package:tams_mobile/features/profile/presentation/controllers/profile_provider.dart';
import 'package:tams_mobile/features/profile/presentation/screens/profile_screen.dart';
import 'package:tams_mobile/features/profile/presentation/widgets/sign_out_sheet.dart';
import 'package:tams_mobile/features/shell/presentation/widgets/shell_header.dart';
import 'package:tams_mobile/routing/app_router.dart';
import 'package:tams_mobile/routing/locations.dart';

import '../../helpers/audit_fixtures.dart';
import '../../helpers/audit_overrides.dart';
import '../../helpers/fake_alerts_repository.dart';
import '../../helpers/fake_audit_repository.dart';
import '../../helpers/fake_approvals_repository.dart';
import '../../helpers/fake_loans_repository.dart';
import '../../helpers/fake_profile_repository.dart';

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
  FakeProfileRepository? profile,
  FakeClock? clock,
  String initialLocation = homeLocation,
}) async {
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [shellRoute(), profileRoute],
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
        if (clock != null) clockProvider.overrideWithValue(clock.call),
        profileRepositoryProvider.overrideWithValue(
          profile ?? FakeProfileRepository(),
        ),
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
  // The profile screen saves a changed role with the session.
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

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

  testWidgets('a confirm sheet covers the nav bar, so a tap there stays on '
      'the tab', (tester) async {
    final router = await _pumpShell(tester);
    unawaited(
      showConfirmSheet(
        tester.element(find.text('No pending approvals')),
        title: 'Decline request?',
        message: 'The student is told.',
        confirmLabel: 'Decline',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Decline request?'), findsOneWidget);

    await tester.tapAt(
      tester.getCenter(find.byType(NavigationDestination).last),
    );
    await tester.pumpAndSettle();

    // The sheet is over the bar, so the tap lands on the sheet.
    expect(find.text('Decline request?'), findsOneWidget);
    expect(router.routeInformationProvider.value.uri.path, '/approvals');
  });

  testWidgets('opens on Approvals with its empty state', (tester) async {
    await _pumpShell(tester);

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.text('No pending approvals'), findsOneWidget);
    expect(find.byTooltip('Profile'), findsOneWidget);
    expect(find.byTooltip('Sign out'), findsNothing);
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

    testWidgets('a role changed on the server changes the tabs', (
      tester,
    ) async {
      final router = await _pumpShell(
        tester,
        auth: _FakeAuth(UserRole.instructor),
        profile: FakeProfileRepository(testProfile(role: UserRole.techStaff)),
      );
      expect(_barLabels(tester), ['Approvals', 'My Loans', 'Alerts']);

      router.push(profileLocation);
      await tester.pumpAndSettle();
      expect(find.text('Technical Personnel'), findsWidgets);
      expect(find.byType(ProfileScreen), findsOneWidget, reason: 'stays open');

      router.pop();
      await tester.pumpAndSettle();

      expect(_barLabels(tester), ['Audit', 'Alerts']);
      expect(
        find.descendant(
          of: find.byType(ShellHeader),
          matching: find.text('Audit'),
        ),
        findsOneWidget,
        reason: 'Approvals went with the old role',
      );
      expect(find.text('No rooms yet'), findsOneWidget);
    });
  });

  group('profile', () {
    testWidgets('the header button opens the profile', (tester) async {
      await _pumpShell(tester);

      await tester.tap(find.byTooltip('Profile'));
      await tester.pumpAndSettle();

      expect(find.byType(ProfileScreen), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing, reason: 'covers it');
    });

    testWidgets('a double tap opens one profile', (tester) async {
      final profile = FakeProfileRepository();
      final router = await _pumpShell(tester, profile: profile);
      router.go('/alerts');
      await tester.pumpAndSettle();

      // Where the user's finger lands: before go_router adds the page,
      // then while it slides in.
      final button = tester.getCenter(find.byTooltip('Profile'));
      await tester.tapAt(button);
      await tester.tapAt(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(button);
      await tester.pumpAndSettle();

      expect(profile.calls, 1);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileScreen), findsNothing);
      expect(router.routeInformationProvider.value.uri.path, '/alerts');
    });

    testWidgets('opens again after a go replaced it', (tester) async {
      final router = await _pumpShell(tester);

      await tester.tap(find.byTooltip('Profile'));
      await tester.pumpAndSettle();
      // As a notification tap does: the profile is never popped.
      router.go('/alerts');
      await tester.pumpAndSettle();
      expect(find.byType(ProfileScreen), findsNothing);

      await tester.tap(find.byTooltip('Profile'));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileScreen), findsOneWidget);
    });

    testWidgets('back returns to the tab it was opened from', (tester) async {
      final router = await _pumpShell(tester);
      router.go('/alerts');
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(find.byType(ProfileScreen), findsNothing);
      expect(router.routeInformationProvider.value.uri.path, '/alerts');
    });

    testWidgets('each visit loads the latest details', (tester) async {
      final profile = FakeProfileRepository();
      final router = await _pumpShell(tester, profile: profile);

      for (var visit = 1; visit <= 2; visit++) {
        router.push(profileLocation);
        await tester.pumpAndSettle();
        router.pop();
        await tester.pumpAndSettle();
        expect(profile.calls, visit);
      }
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

  group('Approvals badge', () {
    final badge = find.byKey(const Key('approvals-badge'));

    Finder count(String text) =>
        find.descendant(of: badge, matching: find.text(text));

    testWidgets('counts the requests still waiting, not the expired ones', (
      tester,
    ) async {
      final clock = FakeClock();
      final now = clock.current;
      await _pumpShell(
        tester,
        clock: clock,
        approvals: FakeApprovalsRepository([
          approval(
            'gone',
            requestedAt: now.subtract(const Duration(seconds: 130)),
            expiresAt: now.subtract(const Duration(seconds: 10)),
          ),
          approval('a', expiresAt: now.add(const Duration(seconds: 100))),
          approval('b', expiresAt: now.add(const Duration(seconds: 110))),
        ]),
      );

      expect(count('2'), findsOneWidget);
    });

    testWidgets('drops a request when it times out', (tester) async {
      final clock = FakeClock();
      final now = clock.current;
      await _pumpShell(
        tester,
        clock: clock,
        approvals: FakeApprovalsRepository([
          approval('a', expiresAt: now.add(const Duration(seconds: 30))),
          approval('b', expiresAt: now.add(const Duration(seconds: 110))),
        ]),
      );
      expect(count('2'), findsOneWidget);

      // Off the Approvals tab, so only the badge is counting down.
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Alerts'),
        ),
      );
      await tester.pumpAndSettle();

      clock.advance(const Duration(seconds: 30));
      await tester.pump(const Duration(seconds: 30));
      await tester.pump();
      expect(count('1'), findsOneWidget);

      clock.advance(const Duration(seconds: 80));
      await tester.pump(const Duration(seconds: 80));
      await tester.pump();
      expect(badge, findsNothing);
    });

    testWidgets('drops a request once it is approved or declined', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        approvals: FakeApprovalsRepository([
          approval('a'),
          approval('b'),
          approval('c'),
        ]),
      );
      expect(count('3'), findsOneWidget);
      final approvals = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      ).read(approvalsControllerProvider.notifier);

      await approvals.decline('a');
      await tester.pumpAndSettle();
      expect(count('2'), findsOneWidget);

      await approvals.approve(
        'b',
        const ApprovalDecision(room: room301, classLength: Duration(hours: 2)),
      );
      await tester.pumpAndSettle();
      expect(count('1'), findsOneWidget);
    });

    testWidgets('none, and no list loaded, for a role that cannot approve', (
      tester,
    ) async {
      final approvals = FakeApprovalsRepository([approval('a')]);
      await _pumpShell(
        tester,
        approvals: approvals,
        auth: _FakeAuth(UserRole.custodian),
        initialLocation: homeFor(UserRole.custodian),
      );

      expect(badge, findsNothing);
      expect(approvals.pendingCalls, 0);
    });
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
    /// Opens the profile and taps its Sign out button.
    Future<void> tapSignOut(WidgetTester tester) async {
      // In the app the router's redirect has already loaded the user.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      );
      await container.read(authControllerProvider.future);
      await tester.tap(find.byTooltip('Profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('profile-sign-out')));
      await tester.pumpAndSettle();
    }

    Future<_FakeAuth> openSheet(WidgetTester tester) async {
      final auth = _FakeAuth();
      await _pumpShell(tester, auth: auth);
      await tapSignOut(tester);
      return auth;
    }

    testWidgets('asks first instead of signing out on tap', (tester) async {
      final auth = await openSheet(tester);

      expect(find.text('Sign out?'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SignOutSheet),
          matching: find.textContaining('teacher@school.edu'),
        ),
        findsOneWidget,
      );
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
      await tapSignOut(tester);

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
      await tester.tap(
        find.byKey(const Key('profile-sign-out')),
        warnIfMissed: false,
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Sign out?'), findsNothing);
      expect(auth.logouts, 1);

      auth.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('signing-out')), findsNothing);
    });
  });
}
