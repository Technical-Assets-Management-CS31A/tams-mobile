import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tams_mobile/features/auth/domain/entities/user.dart';
import 'package:tams_mobile/features/auth/domain/entities/user_role.dart';
import 'package:tams_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:tams_mobile/features/profile/presentation/controllers/profile_provider.dart';
import 'package:tams_mobile/features/profile/presentation/screens/profile_screen.dart';

import '../../helpers/fake_profile_repository.dart';

/// Signed in with what the phone saved at sign-in.
class _SavedAuth extends AuthController {
  @override
  Future<User?> build() async => const User(
    email: 'teacher@school.edu',
    token: 'test-token',
    id: 'user-1',
    role: UserRole.instructor,
    name: 'Maria Saved',
  );
}

Future<void> _pump(WidgetTester tester, FakeProfileRepository profile) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(_SavedAuth.new),
        profileRepositoryProvider.overrideWithValue(profile),
      ],
      child: const MaterialApp(home: ProfileScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('shows the account from the server', (tester) async {
    await _pump(
      tester,
      FakeProfileRepository(
        testProfile(role: UserRole.instructor, isEventCoordinator: true),
      ),
    );

    expect(find.text('Maria Santos'), findsOneWidget);
    expect(find.text('teacher@school.edu'), findsOneWidget);
    expect(find.text('EMP-0042'), findsOneWidget);
    expect(find.text('Instructor'), findsNWidgets(2), reason: 'under the name');
    expect(find.byKey(const Key('event-coordinator')), findsOneWidget);
    expect(find.byKey(const Key('profile-load-error')), findsNothing);
    expect(find.byKey(const Key('profile-sign-out')), findsOneWidget);
  });

  testWidgets('leaves out what the account does not have', (tester) async {
    await _pump(
      tester,
      FakeProfileRepository(testProfile(name: null, employeeNo: null)),
    );

    expect(find.text('Employee no.'), findsNothing);
    expect(find.byKey(const Key('event-coordinator')), findsNothing);
    // With no name on the account, the one saved at sign-in stays.
    expect(find.text('Maria Saved'), findsOneWidget);
  });

  testWidgets('with no name or email from the server, shows the saved ones', (
    tester,
  ) async {
    await _pump(
      tester,
      FakeProfileRepository(testProfile(name: null, email: null)),
    );

    expect(find.text('Maria Saved'), findsOneWidget);
    expect(find.text('teacher@school.edu'), findsOneWidget);
  });

  testWidgets('shows the saved details while loading', (tester) async {
    final profile = FakeProfileRepository()..hold = Completer<void>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_SavedAuth.new),
          profileRepositoryProvider.overrideWithValue(profile),
        ],
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pump();

    // The employee number only the server knows is a placeholder row.
    expect(find.byKey(const Key('profile-loading')), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Maria Saved'), findsOneWidget);
    expect(find.text('Instructor'), findsNWidgets(2));

    profile.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('profile-loading')), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Maria Santos'), findsOneWidget);
  });

  testWidgets('offline, shows the saved details and Retry loads them', (
    tester,
  ) async {
    final profile = FakeProfileRepository()..error = offlineFailure;
    await _pump(tester, profile);

    expect(find.byKey(const Key('profile-load-error')), findsOneWidget);
    expect(find.textContaining("Can't reach the server"), findsOneWidget);
    expect(find.text('Maria Saved'), findsOneWidget);
    expect(find.text('teacher@school.edu'), findsOneWidget);
    expect(find.text('Employee no.'), findsNothing);
    expect(find.byKey(const Key('profile-sign-out')), findsOneWidget);

    profile.error = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(profile.calls, 2);
    expect(find.byKey(const Key('profile-load-error')), findsNothing);
    expect(find.text('EMP-0042'), findsOneWidget);
  });

  testWidgets('a failed refresh shows the error over the loaded details', (
    tester,
  ) async {
    final profile = FakeProfileRepository();
    await _pump(tester, profile);
    expect(find.byKey(const Key('profile-load-error')), findsNothing);

    profile.error = offlineFailure;
    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(profile.calls, 2);
    expect(find.byKey(const Key('profile-load-error')), findsOneWidget);
    // The details from the first load stay underneath.
    expect(find.text('Maria Santos'), findsOneWidget);
    expect(find.text('EMP-0042'), findsOneWidget);
  });

  testWidgets('an unknown role from the server keeps the saved one', (
    tester,
  ) async {
    await _pump(
      tester,
      FakeProfileRepository(testProfile(role: UserRole.unknown)),
    );

    expect(find.text('Instructor'), findsNWidgets(2));
    expect(find.text('No role'), findsNothing);
  });
}
