import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tams_mobile/core/errors/failures.dart';
import 'package:tams_mobile/core/network/token_provider.dart';
import 'package:tams_mobile/core/utils/clock.dart';
import 'package:tams_mobile/features/approvals/domain/entities/pending_approval.dart';
import 'package:tams_mobile/features/approvals/domain/repositories/approvals_repository.dart';
import 'package:tams_mobile/features/approvals/presentation/controllers/approvals_controller.dart';
import 'package:tams_mobile/features/approvals/presentation/screens/approval_request_screen.dart';

import '../../helpers/fake_alerts_repository.dart' show SignedInToken;
import '../../helpers/fake_approvals_repository.dart';

/// Opens the request screen for [id] over a plain page, as the takeover
/// pushes it over the tabs.
Future<FakeApprovalsRepository> _pump(
  WidgetTester tester, {
  List<PendingApproval>? requests,
  FakeApprovalsRepository? repo,
  String id = 'a',
}) async {
  final fake = repo ?? FakeApprovalsRepository(requests ?? [approval('a')]);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        approvalsRepositoryProvider.overrideWithValue(fake),
        authTokenProvider.overrideWith(SignedInToken.new),
        clockProvider.overrideWithValue(FakeClock().call),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ApprovalRequestScreen(sessionId: id),
                  ),
                ),
                child: const Text('Underneath'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Underneath'));
  await tester.pumpAndSettle();
  return fake;
}

final _approve = find.byKey(const Key('request-approve'));
final _decline = find.byKey(const Key('request-decline'));

bool _enabled(WidgetTester tester, Finder button) =>
    tester.widget<ButtonStyleButton>(button).onPressed != null;

void main() {
  testWidgets('shows the student, every item, the time left and the default '
      'room and class length', (tester) async {
    await _pump(
      tester,
      requests: [
        approval(
          'a',
          items: const [
            ApprovalItem(name: 'Epson Projector', assetCode: 'PRJ-0012'),
            ApprovalItem(name: 'HDMI Cable', assetCode: 'CBL-0230'),
          ],
        ),
      ],
    );

    expect(find.text('Borrow request'), findsOneWidget);
    expect(find.text('Maria Santos'), findsOneWidget);
    expect(find.text('2023-00142 · BSCS-3A'), findsOneWidget);
    expect(find.text('Wants to borrow 2 items'), findsOneWidget);
    expect(find.text('Epson Projector'), findsOneWidget);
    expect(find.text('PRJ-0012'), findsOneWidget);
    expect(find.text('HDMI Cable'), findsOneWidget);
    expect(find.text('CBL-0230'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^1:\d\d left$')), findsOneWidget);
    expect(find.text('Room 301 (RM301)'), findsOneWidget);
    for (final label in ['1.5 h', '2 h', '2.5 h', '3 h']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(_enabled(tester, _approve), isTrue);
    expect(_enabled(tester, _decline), isTrue);
  });

  testWidgets('Approve sends the room and class length picked, then closes '
      'and says so', (tester) async {
    final repo = await _pump(tester);

    // On the test's short screen it starts under the buttons.
    await tester.ensureVisible(find.text('2.5 h'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2.5 h'));
    await tester.pumpAndSettle();
    await tester.tap(_approve);
    await tester.pumpAndSettle();

    expect(repo.approved, [
      (
        'a',
        const ApprovalDecision(
          room: room301,
          classLength: Duration(minutes: 150),
        ),
      ),
    ]);
    expect(find.byType(ApprovalRequestScreen), findsNothing);
    expect(find.text('Underneath'), findsOneWidget);
    expect(
      find.text('Approved Epson Projector for Maria Santos · Room 301, 2.5 h'),
      findsOneWidget,
    );
  });

  testWidgets('Approve waits for a room when there is no default', (
    tester,
  ) async {
    final repo = await _pump(
      tester,
      requests: [approval('a', defaultRoomId: null)],
    );
    expect(find.text('Pick a room'), findsOneWidget);
    expect(_enabled(tester, _approve), isFalse);

    await tester.ensureVisible(find.byKey(const Key('request-room')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('request-room')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Audio-Visual Room (AVR)').last);
    await tester.pumpAndSettle();
    await tester.tap(_approve);
    await tester.pumpAndSettle();

    expect(repo.approved.single.$2.room, avr);
  });

  testWidgets('offers only the rooms with a check-in station', (tester) async {
    // The default room, Room 301, has no station.
    final repo = await _pump(
      tester,
      repo: FakeApprovalsRepository([approval('a')])..stationRooms = {avr.id},
    );
    expect(find.text('Pick a room'), findsOneWidget);
    expect(_enabled(tester, _approve), isFalse);

    await tester.ensureVisible(find.byKey(const Key('request-room')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('request-room')));
    await tester.pumpAndSettle();
    expect(find.text('Room 301 (RM301)'), findsNothing);
    await tester.tap(find.text('Audio-Visual Room (AVR)').last);
    await tester.pumpAndSettle();
    await tester.tap(_approve);
    await tester.pumpAndSettle();

    expect(repo.approved.single.$2.room, avr);
  });

  testWidgets('says so when no room has a station', (tester) async {
    await _pump(
      tester,
      repo: FakeApprovalsRepository([approval('a')])..stationRooms = {},
    );
    expect(
      find.text('No room has a check-in station yet. Ask staff to set one up.'),
      findsOneWidget,
    );
    expect(_enabled(tester, _approve), isFalse);
  });

  testWidgets('offers every room when the stations cannot be listed', (
    tester,
  ) async {
    await _pump(
      tester,
      repo: FakeApprovalsRepository([approval('a')])
        ..stationsError = const Failure('Forbidden'),
    );
    expect(find.text('Room 301 (RM301)'), findsOneWidget);
    expect(_enabled(tester, _approve), isTrue);
  });

  testWidgets('Decline asks first, then declines and closes', (tester) async {
    final repo = await _pump(tester);

    await tester.tap(_decline);
    await tester.pumpAndSettle();
    expect(find.text('Decline request?'), findsOneWidget);
    expect(repo.declined, isEmpty);

    await tester.tap(find.byKey(const Key('decline-confirm')));
    await tester.pumpAndSettle();

    expect(repo.declined, ['a']);
    expect(find.byType(ApprovalRequestScreen), findsNothing);
    expect(find.text('Declined request from Maria Santos'), findsOneWidget);
  });

  testWidgets('cancelling the decline sends nothing and stays', (tester) async {
    final repo = await _pump(tester);

    await tester.tap(_decline);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(repo.declined, isEmpty);
    expect(find.byType(ApprovalRequestScreen), findsOneWidget);
  });

  testWidgets('closing decides nothing; the request stays pending', (
    tester,
  ) async {
    final repo = await _pump(tester);

    await tester.tap(find.byKey(const Key('request-close')));
    await tester.pumpAndSettle();

    expect(find.text('Underneath'), findsOneWidget);
    expect(repo.approved, isEmpty);
    expect(repo.declined, isEmpty);
  });

  testWidgets('while frozen, only Decline works', (tester) async {
    final repo = FakeApprovalsRepository()
      ..result = PendingApprovals(items: [approval('a')], frozen: true);
    await _pump(tester, repo: repo);

    expect(find.byKey(const Key('request-frozen')), findsOneWidget);
    expect(_enabled(tester, _approve), isFalse);
    expect(_enabled(tester, _decline), isTrue);
  });

  testWidgets('once time runs out it says the borrow was denied and only '
      'closes', (tester) async {
    final now = DateTime.now();
    await _pump(
      tester,
      requests: [
        approval(
          'a',
          requestedAt: now.subtract(const Duration(seconds: 130)),
          expiresAt: now.subtract(const Duration(seconds: 10)),
        ),
      ],
    );

    expect(find.byKey(const Key('request-expired')), findsOneWidget);
    expect(find.text('Expired'), findsOneWidget);
    expect(
      find.text('No decision in time, so the borrow was denied.'),
      findsOneWidget,
    );
    expect(_approve, findsNothing);
    expect(_decline, findsNothing);

    await tester.tap(find.byKey(const Key('request-done')));
    await tester.pumpAndSettle();
    expect(find.text('Underneath'), findsOneWidget);
  });

  testWidgets('a request no longer pending says so', (tester) async {
    await _pump(tester, id: 'gone');

    expect(find.text('This request is no longer waiting'), findsOneWidget);
    await tester.tap(find.byKey(const Key('request-gone-close')));
    await tester.pumpAndSettle();
    expect(find.text('Underneath'), findsOneWidget);
  });

  testWidgets('decided elsewhere: shows why and that it is gone', (
    tester,
  ) async {
    final repo = FakeApprovalsRepository([approval('a')])
      ..decisionError = const ApprovalFailure(
        'This request was already decided.',
        code: 'APPROVAL_ALREADY_DECIDED',
        requestGone: true,
      );
    await _pump(tester, repo: repo);

    await tester.tap(_approve);
    await tester.pumpAndSettle();

    expect(find.text('This request was already decided.'), findsOneWidget);
    expect(find.text('This request is no longer waiting'), findsOneWidget);
  });
}
