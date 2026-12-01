import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tams_mobile/core/network/token_provider.dart';
import 'package:tams_mobile/features/alerts/presentation/controllers/alerts_controller.dart';
import 'package:tams_mobile/features/approvals/presentation/controllers/approvals_controller.dart';
import 'package:tams_mobile/features/auth/domain/entities/user.dart';
import 'package:tams_mobile/features/auth/domain/entities/user_role.dart';
import 'package:tams_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:tams_mobile/features/splash/presentation/controllers/app_ready_provider.dart';
import 'package:tams_mobile/routing/app_router.dart';
import 'package:tams_mobile/routing/pending_location.dart';

import '../helpers/fake_alerts_repository.dart';
import '../helpers/fake_approvals_repository.dart';

class _SignedIn extends AuthController {
  _SignedIn(this.role);

  final UserRole role;

  @override
  Future<User?> build() async => User(email: 'a@b.c', token: 't', role: role);
}

/// A cold start from a tapped notification: [pending] is set while the
/// splash is up, then the splash ends.
Future<(ProviderContainer, GoRouter)> _coldStart(
  WidgetTester tester, {
  required UserRole role,
  required String pending,
}) async {
  final ready = Completer<void>();
  final container = ProviderContainer(
    overrides: [
      authControllerProvider.overrideWith(() => _SignedIn(role)),
      authTokenProvider.overrideWith(SignedInToken.new),
      appReadyProvider.overrideWith((ref) => ready.future),
      alertsRepositoryProvider.overrideWithValue(FakeAlertsRepository()),
      // The Approvals tab's badge loads the list on every tab.
      approvalsRepositoryProvider.overrideWithValue(FakeApprovalsRepository()),
    ],
  );
  addTearDown(container.dispose);
  final router = container.read(routerProvider);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  container.read(pendingLocationProvider.notifier).set(pending);
  await container.read(authControllerProvider.future);

  ready.complete();
  await tester.pumpAndSettle();
  return (container, router);
}

String _location(GoRouter router) =>
    router.routerDelegate.currentConfiguration.uri.path;

void main() {
  testWidgets('opens the pending screen once the splash ends', (tester) async {
    final (container, router) = await _coldStart(
      tester,
      role: UserRole.instructor,
      pending: '/alerts',
    );

    expect(_location(router), '/alerts', reason: 'not Approvals, the home');
    expect(container.read(pendingLocationProvider), isNull);
  });

  testWidgets("drops a pending screen the role can't open", (tester) async {
    final (container, router) = await _coldStart(
      tester,
      role: UserRole.unknown,
      pending: '/approvals',
    );

    expect(_location(router), '/alerts');
    expect(container.read(pendingLocationProvider), isNull);
  });

  testWidgets('a link to no screen shows a friendly page that goes home', (
    tester,
  ) async {
    final (_, router) = await _coldStart(
      tester,
      role: UserRole.unknown,
      pending: '/alerts',
    );

    router.go('/no-such-screen');
    await tester.pumpAndSettle();
    expect(find.text("This page isn't available"), findsOneWidget);
    expect(find.textContaining('GoException'), findsNothing);

    await tester.tap(find.byKey(const Key('not-found-home')));
    await tester.pumpAndSettle();
    expect(_location(router), '/alerts');
  });
}
