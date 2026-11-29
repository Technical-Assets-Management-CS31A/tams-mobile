import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tams_mobile/core/errors/failures.dart';
import 'package:tams_mobile/core/network/token_provider.dart';
import 'package:tams_mobile/features/alerts/presentation/controllers/alerts_controller.dart';
import 'package:tams_mobile/features/approvals/domain/entities/pending_approval.dart';
import 'package:tams_mobile/features/approvals/presentation/controllers/approvals_controller.dart';
import 'package:tams_mobile/features/auth/domain/entities/user.dart';
import 'package:tams_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:tams_mobile/features/loans/domain/entities/loan_detail.dart';
import 'package:tams_mobile/features/loans/domain/repositories/loans_repository.dart';
import 'package:tams_mobile/features/loans/presentation/controllers/loan_detail_provider.dart';
import 'package:tams_mobile/features/notifications/data/push_messaging.dart';
import 'package:tams_mobile/features/notifications/presentation/controllers/push_notifications.dart';
import 'package:tams_mobile/features/splash/presentation/controllers/app_ready_provider.dart';
import 'package:tams_mobile/routing/app_router.dart';
import 'package:tams_mobile/routing/pending_location.dart';

import '../../helpers/fake_alerts_repository.dart';
import '../../helpers/fake_approvals_repository.dart';

class _FakeMessaging implements PushMessaging {
  final foreground = StreamController<RemoteMessage>.broadcast();
  final opened = StreamController<RemoteMessage>.broadcast();
  final registered = StreamController<String>.broadcast();
  RemoteMessage? initial;
  bool permissionRequested = false;
  bool didRegister = false;

  @override
  Stream<RemoteMessage> get onMessage => foreground.stream;

  @override
  Stream<RemoteMessage> get onMessageOpenedApp => opened.stream;

  @override
  Future<RemoteMessage?> getInitialMessage() async => initial;

  @override
  Future<void> requestPermission() async => permissionRequested = true;

  @override
  Future<void> register() async => didRegister = true;

  @override
  Stream<String> get onRegistered => registered.stream;

  void close() {
    foreground.close();
    opened.close();
    registered.close();
  }
}

class _SignedIn extends AuthController {
  @override
  Future<User?> build() async => const User(email: 'a@b.c', token: 't');
}

class _SignedOut extends AuthController {
  @override
  Future<User?> build() async => null;
}

/// Signed out until [restore], like a cold start before the saved session
/// is read back.
class _RestoredLater extends AuthController {
  @override
  Future<User?> build() async => null;

  void restore() {
    ref.read(authTokenProvider.notifier).set('t');
    state = const AsyncData(User(email: 'a@b.c', token: 't'));
  }
}

RemoteMessage _push(String type, {String? title = 'Title', String? body}) =>
    RemoteMessage(
      data: {'type': type},
      notification: title == null && body == null
          ? null
          : RemoteNotification(title: title, body: body),
    );

/// Loan details fail at once, so the screen settles without the network.
class _NoLoans implements LoansRepository {
  final detailCalls = <String>[];

  @override
  Future<LoansPage> myOpenLoans() async =>
      throw const Failure('Offline in tests.');

  @override
  Future<LoansPage> myLoanHistory({
    LoanHistoryFilter filter = LoanHistoryFilter.all,
    int page = 1,
  }) async => throw const Failure('Offline in tests.');

  @override
  Future<LoanDetail> detail(String id) async {
    detailCalls.add(id);
    throw const Failure('Offline in tests.');
  }
}

RemoteMessage _notice({String? loanId = 'loan-7'}) => RemoteMessage(
  data: {
    'type': 'notice',
    'notificationId': 'n-1',
    'noticeType': 'LOAN_OVERDUE',
    'payload':
        '{"type":"notice","notificationId":"n-1","loanId":'
        '${loanId == null ? 'null' : '"$loanId"'}}',
  },
  notification: const RemoteNotification(title: 'Loan overdue', body: 'Due'),
);

class _Harness {
  _Harness(
    this.container,
    this.router,
    this.messaging,
    this.approvals,
    this.alerts,
    this.loans,
  );

  final ProviderContainer container;
  final GoRouter router;
  final _FakeMessaging messaging;
  final FakeApprovalsRepository approvals;
  final FakeAlertsRepository alerts;
  final _NoLoans loans;

  String get location => router.routerDelegate.currentConfiguration.uri.path;
}

Future<_Harness> _pump(
  WidgetTester tester, {
  bool signedIn = true,
  AuthController Function()? auth,
  String initialLocation = '/approvals',
  RemoteMessage? initialMessage,
}) async {
  final messaging = _FakeMessaging()..initial = initialMessage;
  addTearDown(messaging.close);
  final approvals = FakeApprovalsRepository();
  final alerts = FakeAlertsRepository();
  final loans = _NoLoans();
  final rootKey = GlobalKey<NavigatorState>();
  final router = GoRouter(
    navigatorKey: rootKey,
    initialLocation: initialLocation,
    routes: [shellRoute(rootNavigatorKey: rootKey)],
  );
  addTearDown(router.dispose);

  final container = ProviderContainer(
    // The loan screen's load fails on purpose; a retry timer left pending
    // when a test ends on that screen would fail the test.
    retry: (_, _) => null,
    overrides: [
      pushMessagingProvider.overrideWithValue(messaging),
      authControllerProvider.overrideWith(
        auth ?? (signedIn ? _SignedIn.new : _SignedOut.new),
      ),
      if (signedIn && auth == null)
        authTokenProvider.overrideWith(SignedInToken.new),
      appReadyProvider.overrideWith((ref) async {}),
      routerProvider.overrideWithValue(router),
      approvalsRepositoryProvider.overrideWithValue(approvals),
      alertsRepositoryProvider.overrideWithValue(alerts),
      loansRepositoryProvider.overrideWithValue(loans),
    ],
  );
  addTearDown(container.dispose);
  await container.read(appReadyProvider.future);
  await container.read(authControllerProvider.future);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        scaffoldMessengerKey: container.read(scaffoldMessengerKeyProvider),
        routerConfig: router,
      ),
    ),
  );
  await container.read(pushNotificationsProvider).start();
  await tester.pumpAndSettle();
  return _Harness(container, router, messaging, approvals, alerts, loans);
}

void main() {
  group('tapping a notification', () {
    testWidgets('approval request opens Pending Approvals', (tester) async {
      final h = await _pump(tester, initialLocation: '/alerts');

      h.messaging.opened.add(_push('approval.requested'));
      await tester.pumpAndSettle();

      expect(h.location, '/approvals');
      expect(find.text('No pending approvals'), findsOneWidget);
    });

    testWidgets('overdue loan opens Alerts', (tester) async {
      final h = await _pump(tester);

      h.messaging.opened.add(_push('loan.overdue'));
      await tester.pumpAndSettle();

      expect(h.location, '/alerts');
    });

    testWidgets('a notice opens its loan over Alerts and marks it read', (
      tester,
    ) async {
      final h = await _pump(tester);

      h.messaging.opened.add(_notice());
      await tester.pumpAndSettle();

      expect(h.location, '/alerts/loans/loan-7');
      expect(h.alerts.markedRead, ['n-1']);
      expect(find.text("Couldn't load this loan"), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing, reason: 'full screen');

      // Back goes to the Alerts tab, not out of the app.
      h.router.pop();
      await tester.pumpAndSettle();
      expect(h.location, '/alerts');
    });

    testWidgets('a notice reloads Alerts once, after marking it read', (
      tester,
    ) async {
      final h = await _pump(tester);
      expect(h.alerts.listedPages, [1], reason: 'badge on sign-in');

      h.messaging.opened.add(_notice());
      await tester.pumpAndSettle();

      expect(h.alerts.markedRead, ['n-1']);
      expect(h.alerts.listedPages, [1, 1]);
    });

    testWidgets('a notice reloads Pending Approvals, which it can freeze', (
      tester,
    ) async {
      final h = await _pump(tester);
      expect(h.approvals.pendingCalls, 1);

      h.messaging.opened.add(_notice());
      await tester.pumpAndSettle();

      expect(h.approvals.pendingCalls, 2);
    });

    testWidgets('one that launched the app is marked read once the session '
        'is restored', (tester) async {
      final h = await _pump(
        tester,
        auth: _RestoredLater.new,
        initialMessage: _notice(),
      );
      expect(h.alerts.markedRead, isEmpty, reason: 'no token yet');
      expect(h.container.read(pendingLocationProvider), '/alerts/loans/loan-7');

      (h.container.read(authControllerProvider.notifier) as _RestoredLater)
          .restore();
      await tester.pumpAndSettle();

      expect(h.alerts.markedRead, ['n-1']);
    });

    testWidgets('a notice without a loan opens Alerts', (tester) async {
      final h = await _pump(tester);

      h.messaging.opened.add(_notice(loanId: null));
      await tester.pumpAndSettle();

      expect(h.location, '/alerts');
      expect(h.alerts.markedRead, ['n-1']);
    });

    testWidgets('one that launched the app opens its screen', (tester) async {
      final h = await _pump(tester, initialMessage: _push('instructor.frozen'));

      expect(h.location, '/loans');
    });

    testWidgets('unknown type stays where it is', (tester) async {
      final h = await _pump(tester, initialLocation: '/audit');

      h.messaging.opened.add(_push('station.healthChanged'));
      await tester.pumpAndSettle();

      expect(h.location, '/audit');
      expect(h.container.read(pendingLocationProvider), isNull);
    });

    testWidgets('signed out: waits for sign-in', (tester) async {
      final h = await _pump(tester, signedIn: false);

      h.messaging.opened.add(_push('approval.requested'));
      await tester.pumpAndSettle();

      expect(h.container.read(pendingLocationProvider), '/approvals');
    });
  });

  group('push in the foreground', () {
    testWidgets('shows a snackbar whose View opens the screen', (tester) async {
      final h = await _pump(tester);

      h.messaging.foreground.add(
        _push('LOAN_OVERDUE', title: 'Loan overdue', body: 'Projector P-12'),
      );
      await _showSnackBar(tester);

      expect(find.text('Loan overdue'), findsOneWidget);
      expect(find.text('Projector P-12'), findsOneWidget);
      expect(h.location, '/approvals', reason: 'no navigation until tapped');

      tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
      await tester.pumpAndSettle();
      expect(h.location, '/alerts');
    });

    testWidgets('View on a notice marks it read, as tapping the system '
        'notification does', (tester) async {
      final h = await _pump(tester);

      h.messaging.foreground.add(_notice());
      await _showSnackBar(tester);
      expect(h.alerts.markedRead, isEmpty, reason: 'only seen, not opened');

      tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
      await tester.pumpAndSettle();

      expect(h.location, '/alerts/loans/loan-7');
      expect(h.alerts.markedRead, ['n-1']);
    });

    testWidgets('unknown type shows without a View button', (tester) async {
      final h = await _pump(tester);

      h.messaging.foreground.add(_push('something.new', title: 'Hello'));
      await _showSnackBar(tester);

      expect(find.text('Hello'), findsOneWidget);
      expect(find.text('View'), findsNothing);
    });

    testWidgets('data-only push shows nothing', (tester) async {
      final h = await _pump(tester);

      h.messaging.foreground.add(_push('approval.requested', title: null));
      await _showSnackBar(tester);

      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a new approval request reloads Pending Approvals', (
      tester,
    ) async {
      final h = await _pump(tester);
      expect(h.approvals.pendingCalls, 1);
      h.approvals.result = PendingApprovals(items: [approval('s-1')]);

      // Even data-only: the list must not stay stale.
      h.messaging.foreground.add(_push('approval.requested', title: null));
      await tester.pumpAndSettle();

      expect(h.approvals.pendingCalls, 2);
      expect(find.text('Maria Santos'), findsOneWidget);
    });

    testWidgets('freezes and the alerts behind them reload Pending Approvals, '
        'which has the banner', (tester) async {
      final h = await _pump(tester);
      var calls = h.approvals.pendingCalls;

      for (final type in [
        'instructor.frozen',
        ' instructor.unfrozen ',
        'loan.overdue',
        'warning.issued',
      ]) {
        h.messaging.foreground.add(_push(type, title: null));
        await tester.pumpAndSettle();
        expect(h.approvals.pendingCalls, ++calls, reason: type);
      }
    });

    testWidgets('a loan push reloads the loan detail on screen', (
      tester,
    ) async {
      final h = await _pump(tester, initialLocation: '/loans/loan-7');
      expect(h.loans.detailCalls, ['loan-7']);

      h.messaging.foreground.add(_push('loan.overdue', title: null));
      await tester.pumpAndSettle();

      expect(h.loans.detailCalls, ['loan-7', 'loan-7']);
    });

    testWidgets('other pushes leave the list alone', (tester) async {
      final h = await _pump(tester);

      h.messaging.foreground.add(_push('loan.created', title: null));
      await tester.pumpAndSettle();

      expect(h.approvals.pendingCalls, 1);
    });
  });

  group('registration', () {
    testWidgets('signed in: asks permission and registers', (tester) async {
      final h = await _pump(tester);

      expect(h.messaging.permissionRequested, isTrue);
      expect(h.messaging.didRegister, isTrue);
    });

    testWidgets('signed out: does neither', (tester) async {
      final h = await _pump(tester, signedIn: false);

      expect(h.messaging.permissionRequested, isFalse);
      expect(h.messaging.didRegister, isFalse);
    });
  });
}

/// Delivers the stream event, then runs the snackbar's entrance animation.
Future<void> _showSnackBar(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}
