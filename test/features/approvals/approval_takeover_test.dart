import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tams_mobile/core/network/token_provider.dart';
import 'package:tams_mobile/features/alerts/presentation/controllers/alerts_controller.dart';
import 'package:tams_mobile/features/approvals/domain/entities/pending_approval.dart';
import 'package:tams_mobile/features/approvals/presentation/controllers/approval_takeover.dart';
import 'package:tams_mobile/features/approvals/presentation/controllers/approvals_controller.dart';
import 'package:tams_mobile/features/auth/domain/entities/user.dart';
import 'package:tams_mobile/features/auth/domain/entities/user_role.dart';
import 'package:tams_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:tams_mobile/features/loans/presentation/controllers/loan_detail_provider.dart';
import 'package:tams_mobile/features/notifications/data/notification_sound.dart';
import 'package:tams_mobile/features/splash/presentation/controllers/app_ready_provider.dart';
import 'package:tams_mobile/routing/app_router.dart';
import 'package:tams_mobile/routing/locations.dart';
import 'package:tams_mobile/routing/pending_location.dart';

import '../../helpers/disposing_provider_scope.dart';
import '../../helpers/fake_alerts_repository.dart';
import '../../helpers/fake_approvals_repository.dart';
import '../../helpers/fake_loans_repository.dart';

class _FakeSound implements NotificationSound {
  int plays = 0;

  @override
  Future<void> play() async => plays++;
}

class _Instructor extends AuthController {
  @override
  Future<User?> build() async =>
      const User(email: 'a@b.c', token: 't', role: UserRole.instructor);
}

/// An instructor whose saved session is read back once [restored] completes.
class _RestoredLater extends AuthController {
  _RestoredLater(this.restored);

  final Future<void> restored;

  @override
  Future<User?> build() async {
    await restored;
    return const User(email: 'a@b.c', token: 't', role: UserRole.instructor);
  }
}

class _Custodian extends AuthController {
  @override
  Future<User?> build() async =>
      const User(email: 'c@b.c', token: 't', role: UserRole.custodian);
}

class _Harness {
  _Harness(this.container, this.router, this.approvals, this.sound);

  final ProviderContainer container;
  final GoRouter router;
  final FakeApprovalsRepository approvals;
  final _FakeSound sound;

  /// The screen on top, including one pushed over the tabs.
  String get location => router.state.uri.path;

  /// A push or live event: the list is fetched again.
  Future<void> reload(WidgetTester tester, List<PendingApproval> items) async {
    approvals.result = PendingApprovals(items: items);
    container.invalidate(approvalsControllerProvider);
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('request-close')));
    await tester.pumpAndSettle();
  }
}

Future<_Harness> _pump(
  WidgetTester tester, {
  List<PendingApproval> requests = const [],
  AuthController Function() auth = _Instructor.new,
  String initialLocation = '/approvals',
}) async {
  final approvals = FakeApprovalsRepository(requests);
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
    overrides: [
      authControllerProvider.overrideWith(auth),
      authTokenProvider.overrideWith(SignedInToken.new),
      appReadyProvider.overrideWith((ref) async {}),
      routerProvider.overrideWithValue(router),
      approvalsRepositoryProvider.overrideWithValue(approvals),
      alertsRepositoryProvider.overrideWithValue(FakeAlertsRepository()),
      loansRepositoryProvider.overrideWithValue(FakeLoansRepository()),
      notificationSoundProvider.overrideWithValue(sound),
    ],
  );
  addTearDown(container.dispose);
  await container.read(appReadyProvider.future);
  await container.read(authControllerProvider.future);

  await tester.pumpWidget(
    DisposingProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  container.read(approvalTakeoverProvider).start();
  await tester.pumpAndSettle();
  return _Harness(container, router, approvals, sound);
}

void main() {
  testWidgets('a waiting request opens over the whole screen, with the '
      'notification sound', (tester) async {
    final h = await _pump(tester, requests: [approval('a')]);

    expect(h.location, '/approval-request/a');
    expect(find.byType(NavigationBar), findsNothing, reason: 'full screen');
    expect(find.byKey(const Key('request-approve')), findsOneWidget);
    expect(h.sound.plays, 1);
  });

  testWidgets('a new request opens when it arrives, over the tab the user '
      'is on', (tester) async {
    final h = await _pump(tester, initialLocation: '/alerts');
    expect(h.location, '/alerts');

    await h.reload(tester, [approval('a')]);
    expect(h.location, '/approval-request/a');

    await h.close(tester);
    expect(h.location, '/alerts', reason: 'back where they were');
  });

  testWidgets('closed undecided, it doesn\'t open again, but the next new '
      'one does', (tester) async {
    final h = await _pump(tester, requests: [approval('a')]);
    await h.close(tester);
    expect(h.location, '/approvals');

    await h.reload(tester, [approval('a')]);
    expect(h.location, '/approvals');

    await h.reload(tester, [approval('a'), approval('b')]);
    expect(h.location, '/approval-request/b');
    expect(h.sound.plays, 2);
  });

  testWidgets('requests arriving together open one after another', (
    tester,
  ) async {
    final h = await _pump(tester, requests: [approval('a'), approval('b')]);
    expect(h.location, '/approval-request/a');

    await h.close(tester);
    expect(h.location, '/approval-request/b');

    await h.close(tester);
    expect(h.location, '/approvals');
  });

  testWidgets('a request whose push launched the app opens once, after the '
      'splash and the session', (tester) async {
    final restored = Completer<void>();
    final ready = Completer<void>();
    final approvals = FakeApprovalsRepository([approval('a')]);
    final sound = _FakeSound();
    final container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith(
          () => _RestoredLater(restored.future),
        ),
        authTokenProvider.overrideWith(SignedInToken.new),
        appReadyProvider.overrideWith((ref) => ready.future),
        approvalsRepositoryProvider.overrideWithValue(approvals),
        alertsRepositoryProvider.overrideWithValue(FakeAlertsRepository()),
        loansRepositoryProvider.overrideWithValue(FakeLoansRepository()),
        notificationSoundProvider.overrideWithValue(sound),
      ],
    );
    addTearDown(container.dispose);
    final router = container.read(routerProvider);
    await tester.pumpWidget(
      DisposingProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    // What tapping its push does before the session is restored.
    container.read(approvalTakeoverProvider)
      ..start()
      ..markSeen('a');
    container
        .read(pendingLocationProvider.notifier)
        .set(approvalRequestLocation('a'));
    // The session is restored and the list loads, still under the splash.
    restored.complete();
    await container.read(authControllerProvider.future);
    await container.read(approvalsControllerProvider.future);

    ready.complete();
    await tester.pumpAndSettle();

    expect(router.state.uri.path, '/approval-request/a');
    expect(
      find.byKey(const Key('request-approve'), skipOffstage: false),
      findsOneWidget,
      reason: 'not a second copy over it',
    );
    expect(sound.plays, 0, reason: 'the OS already played it');
  });

  testWidgets('a request already expired does not open', (tester) async {
    final now = DateTime.now();
    final h = await _pump(
      tester,
      requests: [
        approval(
          'a',
          requestedAt: now.subtract(const Duration(seconds: 130)),
          expiresAt: now.subtract(const Duration(seconds: 10)),
        ),
      ],
    );

    expect(h.location, '/approvals');
    expect(h.sound.plays, 0);
  });

  testWidgets('in the background nothing opens until the app is back', (
    tester,
  ) async {
    final h = await _pump(tester);

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await h.reload(tester, [approval('a')]);
    expect(h.location, '/approvals');

    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(h.location, '/approval-request/a');
  });

  testWidgets('roles that don\'t approve never load or open requests', (
    tester,
  ) async {
    final h = await _pump(
      tester,
      auth: _Custodian.new,
      initialLocation: '/alerts',
      requests: [approval('a')],
    );

    expect(h.location, '/alerts');
    expect(h.approvals.pendingCalls, 0);
  });
}
