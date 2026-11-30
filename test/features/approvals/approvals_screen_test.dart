import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tams_mobile/core/errors/failures.dart';
import 'package:tams_mobile/core/network/token_provider.dart';
import 'package:tams_mobile/core/utils/clock.dart';
import 'package:tams_mobile/features/approvals/domain/entities/pending_approval.dart';
import 'package:tams_mobile/features/approvals/domain/repositories/approvals_repository.dart';
import 'package:tams_mobile/features/approvals/presentation/controllers/approvals_controller.dart';
import 'package:tams_mobile/features/approvals/presentation/screens/approvals_screen.dart';
import 'package:tams_mobile/features/approvals/presentation/widgets/student_avatar.dart';

import '../../helpers/fake_alerts_repository.dart' show SignedInToken;
import '../../helpers/fake_approvals_repository.dart';

Future<FakeApprovalsRepository> _pump(
  WidgetTester tester, {
  List<PendingApproval>? requests,
  FakeApprovalsRepository? repo,
  FakeClock? clock,
  Widget Function(Widget screen)? wrap,
}) async {
  final fake =
      repo ??
      FakeApprovalsRepository(
        requests ??
            [
              approval('a'),
              approval(
                'b',
                studentName: 'John Dela Cruz',
                itemName: 'HDMI Cable',
                assetCode: 'CBL-0230',
              ),
            ],
      );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        approvalsRepositoryProvider.overrideWithValue(fake),
        authTokenProvider.overrideWith(SignedInToken.new),
        clockProvider.overrideWithValue((clock ?? FakeClock()).call),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: (wrap ?? (screen) => screen)(const ApprovalsScreen()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

Finder _onCard(String student, Finder matching) => find.descendant(
  of: find.ancestor(of: find.text(student), matching: find.byType(Card)),
  matching: matching,
);

Finder _approveOn(String student) =>
    _onCard(student, find.widgetWithText(FilledButton, 'Approve'));

Finder _declineOn(String student) =>
    _onCard(student, find.widgetWithText(TextButton, 'Decline'));

void main() {
  testWidgets('lists each request with photo, student, item and time left', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.byType(StudentAvatar), findsNWidgets(2));
    expect(find.text('MS'), findsOneWidget); // initials when no photo
    expect(find.text('Maria Santos'), findsOneWidget);
    expect(find.text('2023-00142 · BSCS-3A'), findsNWidgets(2));
    expect(find.text('Epson Projector'), findsOneWidget);
    expect(find.text('PRJ-0012'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^1:\d\d left$')), findsNWidgets(2));
    expect(find.text('John Dela Cruz'), findsOneWidget);
  });

  testWidgets('a checkout with several items says how many more', (
    tester,
  ) async {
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
    expect(find.text('Epson Projector + 1 more'), findsOneWidget);
  });

  testWidgets('approve: default room is pre-filled, pick a class length', (
    tester,
  ) async {
    final repo = await _pump(tester);

    await tester.tap(_approveOn('Maria Santos'));
    await tester.pumpAndSettle();
    expect(find.text('Approve request'), findsOneWidget);

    // Every class length from 1.5 to 3 h is offered.
    for (final label in ['1.5 h', '2 h', '2.5 h', '3 h']) {
      expect(find.text(label), findsOneWidget);
    }
    // The instructor's default room is already picked, so Approve is ready.
    expect(find.text('Room 301 (RM301)'), findsOneWidget);
    final confirm = find.byKey(const Key('approve-confirm'));
    expect(tester.widget<ButtonStyleButton>(confirm).onPressed, isNotNull);

    await tester.tap(find.text('2.5 h'));
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(find.text('Approve request'), findsNothing);
    expect(repo.approved, [
      (
        'a',
        const ApprovalDecision(
          room: room301,
          classLength: Duration(minutes: 150),
        ),
      ),
    ]);
    expect(find.text('Maria Santos'), findsNothing);
    expect(
      find.text('Approved Epson Projector for Maria Santos · Room 301, 2.5 h'),
      findsOneWidget,
    );
  });

  testWidgets('approve: another room can be picked', (tester) async {
    final repo = await _pump(tester);

    await tester.tap(_approveOn('Maria Santos'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Audio-Visual Room (AVR)').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('approve-confirm')));
    await tester.pumpAndSettle();

    expect(repo.approved.single.$2.room, avr);
    expect(repo.approved.single.$2.classLength, const Duration(minutes: 90));
  });

  testWidgets('approve: without a default room, a room must be picked', (
    tester,
  ) async {
    await _pump(tester, requests: [approval('a', defaultRoomId: null)]);

    await tester.tap(_approveOn('Maria Santos'));
    await tester.pumpAndSettle();
    final confirm = find.byKey(const Key('approve-confirm'));
    expect(tester.widget<ButtonStyleButton>(confirm).onPressed, isNull);
  });

  testWidgets('closing the sheet keeps the request', (tester) async {
    final repo = await _pump(tester);

    await tester.tap(_approveOn('Maria Santos'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10)); // tap the scrim
    await tester.pumpAndSettle();

    expect(find.text('Approve request'), findsNothing);
    expect(repo.approved, isEmpty);
    expect(find.text('Maria Santos'), findsOneWidget);
  });

  testWidgets('a refused approve shows why and keeps the request', (
    tester,
  ) async {
    final repo = FakeApprovalsRepository([approval('a')])
      ..decisionError = const ApprovalFailure(
        'Your approval rights are frozen.',
        code: 'INSTRUCTOR_FROZEN',
      );
    await _pump(tester, repo: repo);

    await tester.tap(_approveOn('Maria Santos'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('approve-confirm')));
    await tester.pumpAndSettle();

    expect(find.text('Your approval rights are frozen.'), findsOneWidget);
    expect(find.text('Maria Santos'), findsOneWidget);
  });

  testWidgets('decline asks first, then sends it', (tester) async {
    final repo = await _pump(tester);

    await tester.tap(_declineOn('Maria Santos'));
    await tester.pumpAndSettle();
    expect(find.text('Decline request?'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repo.declined, isEmpty);

    await tester.tap(_declineOn('Maria Santos'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('decline-confirm')));
    await tester.pumpAndSettle();

    expect(repo.declined, ['a']);
    expect(find.text('Maria Santos'), findsNothing);
    expect(find.text('Declined request from Maria Santos'), findsOneWidget);
  });

  testWidgets('a decline the server says expired marks the card expired', (
    tester,
  ) async {
    final repo = FakeApprovalsRepository([approval('a')])
      ..decisionError = const ApprovalFailure(
        'This request timed out and the borrow was denied.',
        code: ApprovalFailure.expired,
        requestGone: true,
      );
    await _pump(tester, repo: repo);

    await tester.tap(_declineOn('Maria Santos'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('decline-confirm')));
    await tester.pumpAndSettle();

    expect(
      find.text('This request timed out and the borrow was denied.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('approval-expired')), findsOneWidget);
    expect(_onCard('Maria Santos', find.text('Expired')), findsOneWidget);
  });

  group('120 s countdown', () {
    late FakeClock clock;
    late DateTime t0;

    /// A request made at [t0], expiring 120 s later.
    PendingApproval fresh(String id, {String studentName = 'Maria Santos'}) =>
        approval(
          id,
          studentName: studentName,
          requestedAt: t0,
          expiresAt: t0.add(const Duration(seconds: 120)),
        );

    /// Moves the clock on and lets the screen's ticker see it.
    Future<void> elapse(WidgetTester tester, Duration by) async {
      clock.advance(by);
      await tester.pump(const Duration(seconds: 1));
    }

    LinearProgressIndicator bar(WidgetTester tester, String student) =>
        tester.widget(_onCard(student, find.byType(LinearProgressIndicator)));

    setUp(() {
      t0 = DateTime(2026, 11, 18, 9);
      clock = FakeClock(t0);
    });

    testWidgets('counts down every second with a shrinking bar', (
      tester,
    ) async {
      await _pump(tester, requests: [fresh('a')], clock: clock);
      expect(_onCard('Maria Santos', find.text('2:00 left')), findsOneWidget);
      expect(bar(tester, 'Maria Santos').value, 1);

      await elapse(tester, const Duration(seconds: 1));
      expect(_onCard('Maria Santos', find.text('1:59 left')), findsOneWidget);

      await elapse(tester, const Duration(seconds: 59));
      expect(_onCard('Maria Santos', find.text('1:00 left')), findsOneWidget);
      expect(bar(tester, 'Maria Santos').value, 0.5);
    });

    testWidgets('turns red in the last 30 s', (tester) async {
      await _pump(tester, requests: [fresh('a')], clock: clock);
      final theme = Theme.of(tester.element(find.byType(ApprovalsScreen)));
      expect(bar(tester, 'Maria Santos').color, theme.colorScheme.primary);

      await elapse(tester, const Duration(seconds: 91));
      expect(_onCard('Maria Santos', find.text('0:29 left')), findsOneWidget);
      expect(bar(tester, 'Maria Santos').color, theme.colorScheme.error);
    });

    testWidgets('switches to expired when time runs out, then dismisses', (
      tester,
    ) async {
      final repo = await _pump(
        tester,
        requests: [
          fresh('a'),
          approval(
            'b',
            studentName: 'John Dela Cruz',
            requestedAt: t0,
            expiresAt: t0.add(const Duration(seconds: 200)),
          ),
        ],
        clock: clock,
      );

      await elapse(tester, const Duration(seconds: 119));
      expect(_onCard('Maria Santos', find.text('0:01 left')), findsOneWidget);
      expect(_approveOn('Maria Santos'), findsOneWidget);

      await elapse(tester, const Duration(seconds: 1));
      // Still listed, but expired: no way to approve or decline it.
      expect(find.text('Maria Santos'), findsOneWidget);
      expect(_onCard('Maria Santos', find.text('Expired')), findsOneWidget);
      expect(
        _onCard(
          'Maria Santos',
          find.text('No decision in time, so the borrow was denied.'),
        ),
        findsOneWidget,
      );
      expect(_approveOn('Maria Santos'), findsNothing);
      expect(_declineOn('Maria Santos'), findsNothing);
      expect(bar(tester, 'Maria Santos').value, 0);
      // The other request is unaffected.
      expect(_onCard('John Dela Cruz', find.text('1:20 left')), findsOneWidget);

      await tester.tap(_onCard('Maria Santos', find.text('Dismiss')));
      await tester.pumpAndSettle();
      expect(find.text('Maria Santos'), findsNothing);
      expect(find.text('John Dela Cruz'), findsOneWidget);
      expect(repo.declined, isEmpty);
      expect(repo.approved, isEmpty);
    });

    testWidgets('a request that arrives already expired shows as expired', (
      tester,
    ) async {
      clock.advance(const Duration(seconds: 130));
      await _pump(tester, requests: [fresh('a')], clock: clock);
      expect(find.byKey(const Key('approval-expired')), findsOneWidget);
      expect(find.text('No pending approvals'), findsNothing);
    });

    testWidgets('the approve sheet counts down and locks on expiry', (
      tester,
    ) async {
      final repo = await _pump(tester, requests: [fresh('a')], clock: clock);
      await elapse(tester, const Duration(seconds: 100));

      await tester.tap(_approveOn('Maria Santos'));
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      expect(
        find.descendant(of: sheet, matching: find.text('0:20 left')),
        findsOneWidget,
      );
      final confirm = find.byKey(const Key('approve-confirm'));
      expect(tester.widget<ButtonStyleButton>(confirm).onPressed, isNotNull);

      await elapse(tester, const Duration(seconds: 20));
      expect(
        find.descendant(of: sheet, matching: find.text('Expired')),
        findsOneWidget,
      );
      expect(
        find.text('This request expired and the borrow was denied.'),
        findsOneWidget,
      );
      expect(tester.widget<ButtonStyleButton>(confirm).onPressed, isNull);
      expect(repo.approved, isEmpty);
    });

    testWidgets('a decline confirmed after expiry is not sent', (tester) async {
      final repo = await _pump(tester, requests: [fresh('a')], clock: clock);

      await tester.tap(_declineOn('Maria Santos'));
      await tester.pumpAndSettle();
      // The instructor waits too long on the dialog.
      clock.advance(const Duration(seconds: 121));
      await tester.tap(find.byKey(const Key('decline-confirm')));
      await tester.pumpAndSettle();

      expect(repo.declined, isEmpty);
      expect(
        find.text('This request timed out and the borrow was denied.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('approval-expired')), findsOneWidget);
    });

    testWidgets('pull to refresh keeps expired requests until dismissed', (
      tester,
    ) async {
      final repo = await _pump(tester, requests: [fresh('a')], clock: clock);
      await elapse(tester, const Duration(seconds: 121));
      expect(find.byKey(const Key('approval-expired')), findsOneWidget);

      // The server leaves expired requests out.
      repo.result = PendingApprovals.empty;
      await tester.fling(find.text('Maria Santos'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(repo.pendingCalls, 2);
      expect(find.byKey(const Key('approval-expired')), findsOneWidget);

      await tester.tap(_onCard('Maria Santos', find.text('Dismiss')));
      await tester.pumpAndSettle();
      expect(find.text('No pending approvals'), findsOneWidget);
    });

    testWidgets('a new request push keeps expired cards on screen', (
      tester,
    ) async {
      final repo = await _pump(tester, requests: [fresh('a')], clock: clock);
      await elapse(tester, const Duration(seconds: 121));

      repo.result = PendingApprovals(
        items: [
          approval(
            'b',
            studentName: 'John Dela Cruz',
            requestedAt: clock(),
            expiresAt: clock().add(const Duration(seconds: 120)),
          ),
        ],
      );
      // What push_notifications.dart does for `approval.requested`.
      ProviderScope.containerOf(tester.element(find.byType(ApprovalsScreen)))
          .invalidate(approvalsControllerProvider);
      await tester.pumpAndSettle();

      expect(repo.pendingCalls, 2);
      expect(_onCard('Maria Santos', find.text('Expired')), findsOneWidget);
      expect(_onCard('John Dela Cruz', find.text('2:00 left')), findsOneWidget);
    });

    testWidgets('an expired answer shows expired at once, not after a tick', (
      tester,
    ) async {
      final repo = await _pump(tester, requests: [fresh('a')], clock: clock);
      await elapse(tester, const Duration(seconds: 119));
      expect(_onCard('Maria Santos', find.text('0:01 left')), findsOneWidget);

      // Half a second passes on the way to the server, which says the
      // request expired (the phone still had it at "0:01 left").
      repo.whileDeciding = () {
        clock.advance(const Duration(milliseconds: 500));
      };
      repo.decisionError = const ApprovalFailure(
        'This request timed out and the borrow was denied.',
        code: ApprovalFailure.expired,
        requestGone: true,
      );
      await tester.tap(_declineOn('Maria Santos'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('decline-confirm')));
      // Less than one tick: only the decision's answer may update the card.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(repo.declined, isEmpty);
      expect(find.byKey(const Key('approval-expired')), findsOneWidget);
      expect(_approveOn('Maria Santos'), findsNothing);
      expect(_onCard('Maria Santos', find.text('0:01 left')), findsNothing);
    });

    testWidgets('the countdown pauses in the background and catches up', (
      tester,
    ) async {
      await _pump(tester, requests: [fresh('a')], clock: clock);
      final binding = tester.binding;

      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await elapse(tester, const Duration(seconds: 10));
      expect(_onCard('Maria Santos', find.text('2:00 left')), findsOneWidget);

      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(_onCard('Maria Santos', find.text('1:50 left')), findsOneWidget);
    });
  });

  testWidgets('frozen: the banner names each item and student (US-06)', (
    tester,
  ) async {
    final repo = FakeApprovalsRepository()
      ..result = const PendingApprovals(
        items: [],
        frozen: true,
        freezes: [
          ApprovalFreeze(
            id: 'f2',
            reason: FreezeReason.lateArrivalLimit,
            assetName: 'HDMI Cable',
            assetCode: 'CBL-0230',
            studentName: 'Juan Cruz',
          ),
          ApprovalFreeze(
            id: 'f1',
            reason: FreezeReason.overdue,
            assetName: 'Epson Projector',
            assetCode: 'PRJ-0012',
            studentName: 'Maria Santos',
          ),
        ],
      );
    await _pump(tester, repo: repo);

    expect(find.text('HDMI Cable'), findsOneWidget);
    expect(find.text('CBL-0230 · Borrowed by Juan Cruz'), findsOneWidget);
    expect(find.text('4th late arrival'), findsOneWidget);
    expect(find.text('Epson Projector'), findsOneWidget);
    expect(find.text('PRJ-0012 · Borrowed by Maria Santos'), findsOneWidget);
    expect(find.text('Overdue'), findsOneWidget);
    expect(
      find.text('Technical staff must lift the freeze before you can approve.'),
      findsOneWidget,
    );
    expect(find.text('You can still decline requests.'), findsOneWidget);
    // Frozen with nothing pending: the banner, not the empty state.
    expect(find.text('No pending approvals'), findsNothing);
  });

  testWidgets('frozen: banner shows and Approve is disabled', (tester) async {
    final repo = FakeApprovalsRepository()
      ..result = PendingApprovals(frozen: true, items: [approval('a')]);
    await _pump(tester, repo: repo);

    expect(find.text('Approvals frozen'), findsOneWidget);
    expect(
      tester.widget<ButtonStyleButton>(_approveOn('Maria Santos')).onPressed,
      isNull,
    );
    expect(
      tester.widget<ButtonStyleButton>(_declineOn('Maria Santos')).onPressed,
      isNotNull,
    );
  });

  testWidgets('shows the empty state when nothing is pending', (tester) async {
    await _pump(tester, requests: []);
    expect(find.text('No pending approvals'), findsOneWidget);
  });

  testWidgets('load error shows the message and Try again reloads', (
    tester,
  ) async {
    final repo = FakeApprovalsRepository([approval('a')])
      ..pendingError = const Failure("Can't reach the server.");
    await _pump(tester, repo: repo);

    expect(find.text("Couldn't load approvals"), findsOneWidget);
    expect(find.text("Can't reach the server."), findsOneWidget);

    repo.pendingError = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.text('Maria Santos'), findsOneWidget);
  });

  testWidgets('pull to refresh reloads the list', (tester) async {
    final repo = await _pump(tester, requests: []);
    repo.result = PendingApprovals(items: [approval('a')]);

    await tester.fling(
      find.text('No pending approvals'),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();

    expect(repo.pendingCalls, 2);
    expect(find.text('Maria Santos'), findsOneWidget);
  });

  group('reloads every few seconds in case a push is missed', () {
    const every = ApprovalsScreen.pollEvery;

    testWidgets('picks up a request whose push never came', (tester) async {
      final repo = await _pump(tester, requests: []);
      repo.result = PendingApprovals(items: [approval('a')]);

      await tester.pump(every);
      await tester.pump();

      expect(repo.pendingCalls, 2);
      expect(find.text('Maria Santos'), findsOneWidget);

      await tester.pump(every);
      expect(repo.pendingCalls, 3);
    });

    testWidgets('not while another tab is showing', (tester) async {
      final visible = ValueNotifier(false);
      addTearDown(visible.dispose);
      final repo = await _pump(
        tester,
        // What the tab shell does to the tabs it isn't showing.
        wrap: (screen) => ValueListenableBuilder(
          valueListenable: visible,
          builder: (_, on, _) => TickerMode(enabled: on, child: screen),
        ),
      );

      await tester.pump(every * 3);
      expect(repo.pendingCalls, 1);

      visible.value = true;
      await tester.pump();
      await tester.pump(every);
      expect(repo.pendingCalls, 2);
    });

    testWidgets('not while the app is in the background', (tester) async {
      final repo = await _pump(tester);
      final binding = tester.binding;

      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(every * 3);
      expect(repo.pendingCalls, 1);

      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(every);
      expect(repo.pendingCalls, 2);
    });

    testWidgets('not while a decision is on its way, so the request it '
        'decided does not come back', (tester) async {
      final server = Completer<void>();
      final repo = FakeApprovalsRepository([approval('a')])
        ..decisionGate = server.future;
      await _pump(tester, repo: repo);

      await tester.tap(_declineOn('Maria Santos'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('decline-confirm')));
      await tester.pump();
      await tester.pump(every * 2);
      expect(repo.pendingCalls, 1);

      server.complete();
      repo.result = PendingApprovals.empty;
      await tester.pumpAndSettle();
      expect(find.text('Maria Santos'), findsNothing);

      await tester.pump(every);
      expect(repo.pendingCalls, 2);
    });

    group('a reload already on its way when the instructor acts', () {
      /// Starts a poll and holds the server's answer until [answer]
      /// completes. The fake builds that answer from its `result` then.
      Future<Completer<void>> pollInFlight(
        WidgetTester tester,
        FakeApprovalsRepository repo,
      ) async {
        final answer = Completer<void>();
        repo.pendingGate = answer.future;
        await tester.pump(every);
        expect(repo.pendingCalls, 2);
        return answer;
      }

      Future<void> confirmDecline(WidgetTester tester) async {
        await tester.tap(_declineOn('Maria Santos'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('decline-confirm')));
        await tester.pumpAndSettle();
      }

      testWidgets('does not bring back a request just declined', (
        tester,
      ) async {
        final repo = await _pump(tester, requests: [approval('a')]);
        final answer = await pollInFlight(tester, repo);

        await confirmDecline(tester);
        expect(repo.declined, ['a']);
        expect(find.text('Maria Santos'), findsNothing);

        // The server answered before it saw the decline.
        answer.complete();
        await tester.pumpAndSettle();
        expect(find.text('Maria Santos'), findsNothing);
      });

      testWidgets('does not undo the expired marking of a decline', (
        tester,
      ) async {
        final repo = FakeApprovalsRepository([approval('a')])
          ..decisionError = const ApprovalFailure(
            'This request timed out and the borrow was denied.',
            code: ApprovalFailure.expired,
            requestGone: true,
          );
        await _pump(tester, repo: repo);
        final answer = await pollInFlight(tester, repo);

        await confirmDecline(tester);
        expect(find.byKey(const Key('approval-expired')), findsOneWidget);

        answer.complete();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('approval-expired')), findsOneWidget);
        expect(_declineOn('Maria Santos'), findsNothing);
      });

      testWidgets('does not bring back an expired card just dismissed', (
        tester,
      ) async {
        final now = DateTime.now();
        final repo = await _pump(
          tester,
          requests: [
            approval(
              'a',
              requestedAt: now.subtract(const Duration(seconds: 200)),
              expiresAt: now.subtract(const Duration(seconds: 80)),
            ),
          ],
        );
        // The server leaves expired requests out.
        repo.result = PendingApprovals.empty;
        final answer = await pollInFlight(tester, repo);

        await tester.tap(_onCard('Maria Santos', find.text('Dismiss')));
        await tester.pumpAndSettle();
        expect(find.text('No pending approvals'), findsOneWidget);

        answer.complete();
        await tester.pumpAndSettle();
        expect(find.text('No pending approvals'), findsOneWidget);
      });
    });

    testWidgets('a failed reload keeps the list on screen', (tester) async {
      final repo = await _pump(tester);
      repo.pendingError = const Failure("Can't reach the server.");

      await tester.pump(every);
      await tester.pump();

      expect(repo.pendingCalls, 2);
      expect(find.text('Maria Santos'), findsOneWidget);

      // And it keeps trying.
      repo.pendingError = null;
      repo.result = PendingApprovals.empty;
      await tester.pump(every);
      await tester.pump();
      expect(find.text('No pending approvals'), findsOneWidget);
    });
  });
}
