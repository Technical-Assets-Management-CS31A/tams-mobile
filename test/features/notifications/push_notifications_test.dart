import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tams_mobile/core/errors/failures.dart';
import 'package:tams_mobile/core/network/token_provider.dart';
import 'package:tams_mobile/features/alerts/presentation/controllers/alerts_controller.dart';
import 'package:tams_mobile/features/approvals/domain/entities/pending_approval.dart';
import 'package:tams_mobile/features/approvals/presentation/controllers/approval_takeover.dart';
import 'package:tams_mobile/features/approvals/presentation/controllers/approvals_controller.dart';
import 'package:tams_mobile/features/auth/domain/entities/user.dart';
import 'package:tams_mobile/features/auth/domain/entities/user_role.dart';
import 'package:tams_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:tams_mobile/features/loans/domain/entities/loan_detail.dart';
import 'package:tams_mobile/features/loans/domain/repositories/loans_repository.dart';
import 'package:tams_mobile/features/loans/presentation/controllers/loan_detail_provider.dart';
import 'package:tams_mobile/features/notifications/data/notification_sound.dart';
import 'package:tams_mobile/features/notifications/data/push_messaging.dart';
import 'package:tams_mobile/features/notifications/presentation/controllers/device_token_sync.dart';
import 'package:tams_mobile/features/notifications/presentation/controllers/push_notifications.dart';
import 'package:tams_mobile/features/splash/presentation/controllers/app_ready_provider.dart';
import 'package:tams_mobile/routing/app_router.dart';
import 'package:tams_mobile/routing/pending_location.dart';

import '../../helpers/disposing_provider_scope.dart';
import '../../helpers/fake_alerts_repository.dart';
import '../../helpers/fake_approvals_repository.dart';
import '../../helpers/fake_device_tokens_repository.dart';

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

class _FakeSound implements NotificationSound {
  int plays = 0;

  @override
  Future<void> play() async => plays++;
}

/// An instructor: approval pushes are for them, and they have every tab a
/// push opens.
const _user = User(email: 'a@b.c', token: 't', role: UserRole.instructor);

class _SignedIn extends AuthController {
  @override
  Future<User?> build() async => _user;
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
    state = const AsyncData(_user);
  }
}

/// Starts signed out; [signIn] and the real [logout] switch users, as on a
/// shared phone.
class _Switchable extends AuthController {
  @override
  Future<User?> build() async => null;

  void signIn(User user) {
    ref.read(authTokenProvider.notifier).set(user.token);
    state = AsyncData(user);
  }

  /// What a session renewal does: same user, new access token.
  void renew(String token) {
    ref.read(authTokenProvider.notifier).set(token);
    state = AsyncData(state.requireValue!.withToken(token));
  }
}

const _ana = User(
  email: 'ana@b.c',
  token: 't-ana',
  id: 'u-ana',
  role: UserRole.instructor,
);
const _ben = User(
  email: 'ben@b.c',
  token: 't-ben',
  id: 'u-ben',
  role: UserRole.instructor,
);

RemoteMessage _push(String type, {String? title = 'Title', String? body}) =>
    RemoteMessage(
      data: {'type': type},
      notification: title == null && body == null
          ? null
          : RemoteNotification(title: title, body: body),
    );

/// A borrow request push as tams-backend `FcmApprovalPushSender` sends it.
RemoteMessage _approvalPush(String sessionId) => RemoteMessage(
  data: {
    'type': 'approval.requested',
    'sessionId': sessionId,
    'payload': '{"type":"approval.requested","sessionId":"$sessionId"}',
  },
  notification: const RemoteNotification(
    title: 'Approval request',
    body: 'Maria Santos wants to borrow Epson Projector (PRJ-0012)',
  ),
);

void _background(WidgetTester tester) {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

void _resume(WidgetTester tester) {
  for (final state in [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

/// Every request screen in the stack, including those under the top one.
Finder _requestScreens() =>
    find.byKey(const Key('request-approve'), skipOffstage: false);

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
    this.tokens,
    this.sound,
  );

  final ProviderContainer container;
  final GoRouter router;
  final _FakeMessaging messaging;
  final FakeApprovalsRepository approvals;
  final FakeAlertsRepository alerts;
  final _NoLoans loans;
  final FakeDeviceTokensRepository tokens;
  final _FakeSound sound;

  /// The screen on top, including one pushed over the tabs.
  String get location => router.state.uri.path;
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
  final tokens = FakeDeviceTokensRepository();
  final sound = _FakeSound();
  final rootKey = GlobalKey<NavigatorState>();
  final router = GoRouter(
    navigatorKey: rootKey,
    initialLocation: initialLocation,
    routes: [
      shellRoute(rootNavigatorKey: rootKey),
      approvalRequestRoute,
    ],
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
      deviceTokensRepositoryProvider.overrideWithValue(tokens),
      notificationSoundProvider.overrideWithValue(sound),
    ],
  );
  addTearDown(container.dispose);
  await container.read(appReadyProvider.future);
  await container.read(authControllerProvider.future);

  await tester.pumpWidget(
    DisposingProviderScope(
      container: container,
      child: MaterialApp.router(
        scaffoldMessengerKey: container.read(scaffoldMessengerKeyProvider),
        routerConfig: router,
      ),
    ),
  );
  await container.read(pushNotificationsProvider).start();
  await tester.pumpAndSettle();
  return _Harness(
    container,
    router,
    messaging,
    approvals,
    alerts,
    loans,
    tokens,
    sound,
  );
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

    testWidgets('approval request with its session opens it over the whole '
        'screen, and closing returns to where the user was', (tester) async {
      final h = await _pump(tester, initialLocation: '/alerts');
      h.approvals.result = PendingApprovals(items: [approval('s-1')]);

      h.messaging.opened.add(_approvalPush('s-1'));
      await tester.pumpAndSettle();

      expect(h.location, '/approval-request/s-1');
      expect(find.byType(NavigationBar), findsNothing, reason: 'full screen');
      expect(find.text('Maria Santos'), findsOneWidget);
      expect(find.byKey(const Key('request-approve')), findsOneWidget);
      expect(find.byKey(const Key('request-decline')), findsOneWidget);

      await tester.tap(find.byKey(const Key('request-close')));
      await tester.pumpAndSettle();
      expect(h.location, '/alerts');
      expect(h.sound.plays, 0, reason: 'the OS already played it');
    });

    testWidgets('approval request opens the one tapped, not another one '
        'waiting', (tester) async {
      final h = await _pump(tester, initialLocation: '/alerts');
      // Both arrived while the app was in the background, so neither has
      // opened by itself.
      _background(tester);
      h.approvals.result = PendingApprovals(
        items: [approval('s-1'), approval('s-2')],
      );
      h.container
        ..invalidate(approvalsControllerProvider)
        ..read(approvalTakeoverProvider).start();
      await tester.pumpAndSettle();
      expect(h.location, '/alerts');

      _resume(tester);
      h.messaging.opened.add(_approvalPush('s-2'));
      await tester.pumpAndSettle();

      expect(h.location, '/approval-request/s-2');
      expect(_requestScreens(), findsOneWidget, reason: 'nothing stacked');
      expect(h.sound.plays, 0);

      await tester.tap(find.byKey(const Key('request-close')));
      await tester.pumpAndSettle();
      expect(h.location, '/approval-request/s-1', reason: 'its turn now');
    });

    testWidgets('approval request tapped while another is open opens over '
        'it, and the one under it is back when it closes', (tester) async {
      final h = await _pump(tester, initialLocation: '/alerts');
      h.approvals.result = PendingApprovals(
        items: [approval('s-1'), approval('s-2'), approval('s-3')],
      );
      h.container
        ..invalidate(approvalsControllerProvider)
        ..read(approvalTakeoverProvider).start();
      await tester.pumpAndSettle();
      expect(h.location, '/approval-request/s-1');

      h.messaging.opened.add(_approvalPush('s-2'));
      await tester.pumpAndSettle();
      expect(h.location, '/approval-request/s-2');

      await tester.tap(find.byKey(const Key('request-close')));
      await tester.pumpAndSettle();
      expect(h.location, '/approval-request/s-1', reason: 's-3 waits');
      expect(_requestScreens(), findsOneWidget);

      await tester.tap(find.byKey(const Key('request-close')));
      await tester.pumpAndSettle();
      expect(h.location, '/approval-request/s-3');
    });

    testWidgets('approval request that launched the app opens it once '
        'signed in', (tester) async {
      final h = await _pump(
        tester,
        auth: _RestoredLater.new,
        initialMessage: _approvalPush('s-1'),
      );
      expect(
        h.container.read(pendingLocationProvider),
        '/approval-request/s-1',
      );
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
      final h = await _pump(tester, initialLocation: '/loans');

      h.messaging.opened.add(_push('station.healthChanged'));
      await tester.pumpAndSettle();

      expect(h.location, '/loans');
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

    testWidgets('data-only push shows nothing and stays silent', (
      tester,
    ) async {
      final h = await _pump(tester);

      h.messaging.foreground.add(_push('approval.requested', title: null));
      await _showSnackBar(tester);

      expect(find.byType(SnackBar), findsNothing);
      expect(h.sound.plays, 0);
    });

    testWidgets('plays the notification sound once per push shown, as the '
        'OS does in the background (PRD 10.2)', (tester) async {
      final h = await _pump(tester);
      expect(h.sound.plays, 0);

      h.messaging.foreground.add(_push('LOAN_OVERDUE', title: 'Loan overdue'));
      await _showSnackBar(tester);
      expect(h.sound.plays, 1);

      h.messaging.foreground.add(_notice());
      await _showSnackBar(tester);
      expect(h.sound.plays, 2);
    });

    testWidgets('an approval request shows no banner and no sound: it opens '
        'over the whole screen instead', (tester) async {
      final h = await _pump(tester);
      h.approvals.result = PendingApprovals(items: [approval('s-1')]);

      h.messaging.foreground.add(_approvalPush('s-1'));
      await _showSnackBar(tester);

      expect(find.byType(SnackBar), findsNothing);
      expect(h.sound.plays, 0);
      expect(h.approvals.pendingCalls, 2, reason: 'the reload opens it');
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

  group('sending the push ID to the backend', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    _Switchable auth(_Harness h) =>
        h.container.read(authControllerProvider.notifier) as _Switchable;

    testWidgets('signed in: sends the ID FCM gives', (tester) async {
      final h = await _pump(tester);

      h.messaging.registered.add('fid-1');
      await tester.pumpAndSettle();

      expect(h.tokens.registered, [('fid-1', 'ANDROID')]);
    });

    testWidgets('on iOS, as IOS', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final h = await _pump(tester);

        h.messaging.registered.add('fid-1');
        await tester.pumpAndSettle();

        expect(h.tokens.registered, [('fid-1', 'IOS')]);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('a new ID is sent again', (tester) async {
      final h = await _pump(tester);

      h.messaging.registered.add('fid-1');
      await tester.pumpAndSettle();
      h.messaging.registered.add('fid-2');
      await tester.pumpAndSettle();

      expect(h.tokens.registered, [('fid-1', 'ANDROID'), ('fid-2', 'ANDROID')]);
    });

    testWidgets('a session renewal sends nothing new', (tester) async {
      final h = await _pump(tester, auth: _Switchable.new);
      auth(h).signIn(_ana);
      await tester.pumpAndSettle();
      h.messaging.registered.add('fid-1');
      await tester.pumpAndSettle();

      auth(h).renew('t-ana-2');
      await tester.pumpAndSettle();

      expect(h.tokens.registered, hasLength(1));
    });

    testWidgets('signed out: sends nothing', (tester) async {
      final h = await _pump(tester, signedIn: false);

      h.messaging.registered.add('fid-1');
      await tester.pumpAndSettle();

      expect(h.tokens.registered, isEmpty);
    });

    testWidgets('signing out removes it, and the next user to sign in gets '
        'it', (tester) async {
      final h = await _pump(tester, auth: _Switchable.new);
      auth(h).signIn(_ana);
      await tester.pumpAndSettle();
      h.messaging.registered.add('fid-1');
      await tester.pumpAndSettle();

      await auth(h).logout();
      await tester.pumpAndSettle();
      expect(h.tokens.unregistered, ['fid-1']);

      // FCM doesn't announce the same ID again; the app still has it.
      auth(h).signIn(_ben);
      await tester.pumpAndSettle();
      expect(h.tokens.registered, [('fid-1', 'ANDROID'), ('fid-1', 'ANDROID')]);
    });

    testWidgets('the same user signing in again sends it again', (
      tester,
    ) async {
      final h = await _pump(tester, auth: _Switchable.new);
      auth(h).signIn(_ana);
      await tester.pumpAndSettle();
      h.messaging.registered.add('fid-1');
      await tester.pumpAndSettle();

      await auth(h).logout();
      auth(h).signIn(_ana);
      await tester.pumpAndSettle();

      expect(h.tokens.registered, hasLength(2));
    });

    testWidgets('a failed call shows nothing and is tried again on the next '
        'sign-in', (tester) async {
      final h = await _pump(tester, auth: _Switchable.new);
      h.tokens
        ..registerError = const Failure('Offline')
        ..unregisterError = const Failure('Offline');
      auth(h).signIn(_ana);
      await tester.pumpAndSettle();

      h.messaging.registered.add('fid-1');
      await tester.pumpAndSettle();
      expect(h.tokens.registered, hasLength(1));
      expect(find.byType(SnackBar), findsNothing);
      expect(h.location, '/approvals');

      // Signing out still works when the backend can't be reached.
      await auth(h).logout();
      expect(h.container.read(authControllerProvider).value, isNull);
      expect(h.tokens.unregistered, ['fid-1']);

      h.tokens.registerError = null;
      auth(h).signIn(_ana);
      await tester.pumpAndSettle();
      expect(h.tokens.registered, hasLength(2));
    });

    testWidgets('a session renewed while signing out does not register the '
        'phone again', (tester) async {
      final h = await _pump(tester, auth: _Switchable.new);
      auth(h).signIn(_ana);
      await tester.pumpAndSettle();
      h.messaging.registered.add('fid-1');
      await tester.pumpAndSettle();
      // The access token had expired: the unregister call's 401 renews it.
      h.tokens.whileUnregistering = () async => auth(h).renew('t-ana-2');

      await auth(h).logout();
      await tester.pumpAndSettle();

      expect(h.tokens.unregistered, ['fid-1']);
      expect(h.tokens.registered, hasLength(1));
    });

    testWidgets('signing out waits for a register call in flight', (
      tester,
    ) async {
      final h = await _pump(tester, auth: _Switchable.new);
      final registering = Completer<void>();
      h.tokens.whileRegistering = () => registering.future;
      auth(h).signIn(_ana);
      await tester.pumpAndSettle();
      h.messaging.registered.add('fid-1');
      await tester.pump();

      final loggedOut = auth(h).logout();
      await tester.pump();
      expect(h.tokens.unregistered, isEmpty);

      registering.complete();
      await loggedOut;
      expect(h.tokens.unregistered, ['fid-1']);
    });

    testWidgets('the ID FCM gives is saved for the next run', (tester) async {
      final h = await _pump(tester);

      h.messaging.registered.add('fid-1');
      await tester.pumpAndSettle();

      expect(
        await const FlutterSecureStorage().read(key: 'push_installation_id'),
        'fid-1',
      );
      expect(h.tokens.registered, hasLength(1));
    });

    testWidgets('after a restart, signing in sends the saved ID even though '
        'FCM does not announce it again', (tester) async {
      FlutterSecureStorage.setMockInitialValues({
        'push_installation_id': 'fid-1',
      });
      final h = await _pump(tester, auth: _Switchable.new);

      auth(h).signIn(_ana);
      await tester.pumpAndSettle();
      expect(h.tokens.registered, [('fid-1', 'ANDROID')]);

      await auth(h).logout();
      await tester.pumpAndSettle();
      expect(h.tokens.unregistered, ['fid-1']);

      auth(h).signIn(_ana);
      await tester.pumpAndSettle();
      expect(h.tokens.registered, [('fid-1', 'ANDROID'), ('fid-1', 'ANDROID')]);
    });

    testWidgets('after a restart, a session restored at launch sends the '
        'saved ID once, even if FCM announces it too', (tester) async {
      FlutterSecureStorage.setMockInitialValues({
        'push_installation_id': 'fid-1',
      });
      final h = await _pump(tester);
      expect(h.tokens.registered, [('fid-1', 'ANDROID')]);

      h.messaging.registered.add('fid-1');
      await tester.pumpAndSettle();
      expect(h.tokens.registered, hasLength(1));
    });

    testWidgets('after a restart, a new ID from FCM replaces the saved one', (
      tester,
    ) async {
      FlutterSecureStorage.setMockInitialValues({
        'push_installation_id': 'fid-old',
      });
      final h = await _pump(tester);

      h.messaging.registered.add('fid-new');
      await tester.pumpAndSettle();

      expect(h.tokens.registered.last, ('fid-new', 'ANDROID'));
      expect(
        await const FlutterSecureStorage().read(key: 'push_installation_id'),
        'fid-new',
      );
    });

    testWidgets('signing out right after a restart still removes the saved '
        'ID', (tester) async {
      FlutterSecureStorage.setMockInitialValues({
        'push_installation_id': 'fid-1',
      });
      final h = await _pump(tester, auth: _Switchable.new);
      auth(h).signIn(_ana);
      await tester.pumpAndSettle();

      await auth(h).logout();

      expect(h.tokens.unregistered, ['fid-1']);
    });

    testWidgets('signing out twice still registers on the next sign-in', (
      tester,
    ) async {
      final h = await _pump(tester, auth: _Switchable.new);
      auth(h).signIn(_ana);
      await tester.pumpAndSettle();
      h.messaging.registered.add('fid-1');
      await tester.pumpAndSettle();

      await auth(h).logout();
      await auth(h).logout();
      auth(h).signIn(_ben);
      await tester.pumpAndSettle();

      expect(h.tokens.registered, hasLength(2));
    });
  });
}

/// Delivers the stream event, then runs the snackbar's entrance animation.
Future<void> _showSnackBar(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}
