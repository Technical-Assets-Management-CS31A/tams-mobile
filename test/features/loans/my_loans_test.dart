import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tams_mobile/core/errors/failures.dart';
import 'package:tams_mobile/core/network/token_provider.dart';
import 'package:tams_mobile/core/utils/clock.dart';
import 'package:tams_mobile/core/utils/time_format.dart';
import 'package:tams_mobile/features/approvals/data/models/awaiting_confirm_model.dart';
import 'package:tams_mobile/features/approvals/domain/entities/awaiting_confirm.dart';
import 'package:tams_mobile/features/approvals/domain/entities/pending_approval.dart';
import 'package:tams_mobile/features/approvals/presentation/controllers/approvals_controller.dart';
import 'package:tams_mobile/features/approvals/presentation/controllers/awaiting_confirm_controller.dart';
import 'package:tams_mobile/features/loans/data/models/loan_detail_model.dart';
import 'package:tams_mobile/features/loans/data/repositories/loans_repository_impl.dart';
import 'package:tams_mobile/features/loans/domain/entities/loan_detail.dart';
import 'package:tams_mobile/features/loans/presentation/controllers/loan_detail_provider.dart';
import 'package:tams_mobile/features/loans/presentation/screens/my_loans_screen.dart';

import '../../helpers/fake_alerts_repository.dart' show SignedInToken;
import '../../helpers/fake_approvals_repository.dart';
import '../../helpers/fake_http_adapter.dart';
import '../../helpers/fake_loans_repository.dart';

/// A `GET /loans` item as tams-backend `LoanEndpoints.DtosAsync` sends it.
Map<String, Object?> _item(String id, {Object? checkedOutAt}) => {
  'id': id,
  'loanNo': 'L-2026-$id',
  'type': 'STANDARD',
  'status': 'ACTIVE',
  'custodyState': 'AWAITING_ARRIVAL',
  'asset': {
    'id': 'a-$id',
    'assetCode': 'PRJ-0012',
    'name': 'Epson Projector',
    'status': 'IN_TRANSIT',
  },
  'student': {
    'id': 'st-1',
    'studentNo': '2023-00142',
    'fullName': 'Maria Santos',
    'sectionCode': 'BSCS-3A',
  },
  'destinationRoom': {'id': 'r-1', 'code': 'CL1', 'name': 'Computer Lab 1'},
  'checkedOutAt': checkedOutAt,
  'transitDeadlineAt': '2026-11-18T01:10:00Z',
  'classLengthMinutes': 90,
  'classEndsAt': '2026-11-18T02:30:00Z',
  'graceMinutes': 15,
  'dueAt': '2026-11-18T02:45:00Z',
};

/// A request approved at [at], as `approval.statusChanged` sends it.
AwaitingConfirm _ongoing(
  DateTime at, {
  Object? expiresAt,
  List<Map<String, Object?>> items = const [
    {'id': 'asset-a', 'assetCode': 'PRJ-0012', 'name': 'Epson Projector'},
  ],
}) => parseAwaitingConfirm({
  'sessionId': 's-1',
  'status': 'AWAITING_CONFIRM',
  'student': {'fullName': 'Juan Cruz'},
  'items': items,
  'destinationRoom': {'id': 'r-1', 'code': 'CL2', 'name': 'Computer Lab 2'},
  'classLengthMinutes': 90,
  'expiresAt':
      expiresAt ?? at.add(const Duration(minutes: 1)).toUtc().toIso8601String(),
}, receivedAt: at)!;

void main() {
  group('parse', () {
    test('reads live status fields and the grace', () {
      final page = parseLoansPage({
        'items': [_item('1', checkedOutAt: '2026-11-18T01:00:00Z')],
        'page': 1,
        'pageSize': 100,
        'total': 1,
      }, baseUrl: 'http://test.local');

      final loan = page.items.single;
      expect(page.total, 1);
      expect(loan.assetStatus, 'IN_TRANSIT');
      expect(loan.custodyState, 'AWAITING_ARRIVAL');
      expect(loan.graceMinutes, 15);
      expect(loan.classEndsAt!.toUtc(), DateTime.utc(2026, 11, 18, 2, 30));
      expect(loan.dueAt!.toUtc(), DateTime.utc(2026, 11, 18, 2, 45));
      expect(loan.borrower, 'Maria Santos');
    });

    test('skips a malformed row instead of failing the list', () {
      final page = parseLoansPage({
        'items': [
          _item('1', checkedOutAt: '2026-11-18T01:00:00Z'),
          _item('2'), // no checkedOutAt
          'junk',
        ],
        'total': 3,
      }, baseUrl: 'http://test.local');
      expect(page.items.map((l) => l.id), ['1']);
      expect(page.total, 3);
    });

    test('asks for my open loans, soonest due first', () async {
      final http = FakeHttpAdapter(body: {'items': [], 'total': 0});
      final page = await LoansRepositoryImpl(fakeDio(http)).myOpenLoans();

      expect(page.items, isEmpty);
      expect(http.lastRequest!.path, '/loans');
      expect(http.lastRequest!.queryParameters, {
        'approvedBy': 'me',
        'status': 'open',
        'sort': 'dueAt',
        'pageSize': 100,
      });
    });

    test('a body without items is a Failure', () async {
      final http = FakeHttpAdapter(body: {'loan': {}});
      expect(
        LoansRepositoryImpl(fakeDio(http)).myOpenLoans(),
        throwsA(isA<Failure>()),
      );
    });
  });

  group('liveStatus', () {
    final now = DateTime(2026, 11, 18, 10);
    final later = now.add(const Duration(hours: 1));
    LoanLiveStatus of({
      String status = 'ACTIVE',
      String? custody,
      String? asset,
      DateTime? due,
    }) => openLoan(
      'x',
      dueAt: due ?? later,
      status: status,
      custodyState: custody,
      assetStatus: asset,
    ).liveStatus(now);

    test('maps custody and item status to the board columns', () {
      expect(
        of(custody: 'AWAITING_ARRIVAL', asset: 'IN_TRANSIT'),
        LoanLiveStatus.inTransit,
      );
      expect(
        of(custody: 'VERIFIED', asset: 'IN_ROOM_VERIFIED'),
        LoanLiveStatus.verifiedInRoom,
      );
      // Event loan to a venue without a room station.
      expect(of(custody: 'NOT_REQUIRED'), LoanLiveStatus.verifiedInRoom);
      expect(
        of(custody: 'VERIFIED', asset: 'AT_COUNTER'),
        LoanLiveStatus.atCounter,
      );
      expect(
        of(custody: 'ANOMALY', asset: 'LOCATION_ANOMALY'),
        LoanLiveStatus.anomaly,
      );
      expect(of(), LoanLiveStatus.atCounter);
    });

    test('overdue as soon as the due time (grace included) passes', () {
      expect(of(status: 'OVERDUE'), LoanLiveStatus.overdue);
      expect(
        of(custody: 'VERIFIED', due: now.subtract(const Duration(seconds: 1))),
        LoanLiveStatus.overdue,
      );
      expect(of(custody: 'VERIFIED', due: now), LoanLiveStatus.overdue);
    });

    test('closed loans', () {
      expect(of(status: 'MISSING'), LoanLiveStatus.missing);
      expect(of(status: 'RETURNED'), LoanLiveStatus.returned);
      expect(of(status: 'CANCELLED'), LoanLiveStatus.cancelled);
    });
  });

  test('formatCountdown', () {
    expect(formatCountdown(const Duration(hours: 1, minutes: 5)), '1 h 05 min');
    expect(
      formatCountdown(const Duration(hours: 3, minutes: 30)),
      '3 h 30 min',
    );
    expect(formatCountdown(const Duration(minutes: 4, seconds: 7)), '4:07');
    expect(formatCountdown(const Duration(seconds: 9)), '0:09');
    expect(formatCountdown(const Duration(minutes: -12, seconds: -4)), '12:04');
  });

  group('screen', () {
    late DateTime now;

    Future<FakeLoansRepository> pump(
      WidgetTester tester,
      FakeLoansRepository repo, {
      FakeApprovalsRepository? approvals,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            loansRepositoryProvider.overrideWithValue(repo),
            approvalsRepositoryProvider.overrideWithValue(
              approvals ?? FakeApprovalsRepository(),
            ),
            clockProvider.overrideWithValue(() => now),
            authTokenProvider.overrideWith(SignedInToken.new),
          ],
          child: const MaterialApp(home: Scaffold(body: MyLoansScreen())),
        ),
      );
      // Not pumpAndSettle: the countdown ticks every second.
      await tester.pump();
      await tester.pump();
      return repo;
    }

    setUp(() => now = DateTime(2026, 11, 18, 10));

    testWidgets('shows each loan with its status and countdown', (
      tester,
    ) async {
      await pump(
        tester,
        FakeLoansRepository([
          openLoan(
            'a',
            dueAt: now.add(const Duration(hours: 1, minutes: 5)),
            assetName: 'Projector',
          ),
          openLoan(
            'b',
            dueAt: now.add(const Duration(hours: 2)),
            custodyState: 'AWAITING_ARRIVAL',
            assetStatus: 'IN_TRANSIT',
            transitDeadlineAt: now.add(const Duration(minutes: 7)),
            assetName: 'HDMI Cable',
          ),
          openLoan(
            'c',
            dueAt: now.subtract(const Duration(minutes: 12)),
            status: 'OVERDUE',
            assetName: 'Laptop',
          ),
        ]),
      );

      expect(find.text('Verified in Room'), findsOneWidget);
      expect(find.text('In Transit'), findsOneWidget);
      expect(find.text('Overdue'), findsOneWidget);
      expect(find.text('Due in 1 h 05 min'), findsOneWidget);
      expect(find.text('Overdue by 12:00'), findsOneWidget);
      expect(find.text('Check in at the room within 7:00'), findsOneWidget);
      expect(
        find.text('Due 11:05 AM · class ends 10:50 AM + 15 min grace'),
        findsOneWidget,
      );

      // Overdue comes first, then the soonest due.
      final titles = ['Laptop', 'Projector', 'HDMI Cable'];
      final ys = [for (final t in titles) tester.getTopLeft(find.text(t)).dy];
      expect(ys, orderedEquals([...ys]..sort()));
    });

    testWidgets('the countdown ticks and turns overdue past due', (
      tester,
    ) async {
      await pump(
        tester,
        FakeLoansRepository([
          openLoan('a', dueAt: now.add(const Duration(seconds: 2))),
        ]),
      );
      expect(find.text('Due in 0:02'), findsOneWidget);

      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Due in 0:01'), findsOneWidget);

      now = now.add(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Overdue by 0:02'), findsOneWidget);
      expect(find.text('Overdue'), findsOneWidget);
    });

    testWidgets('frozen: the banner names only loans not listed below', (
      tester,
    ) async {
      final approvals = FakeApprovalsRepository()
        ..result = const PendingApprovals(
          items: [],
          frozen: true,
          freezes: [
            // Still open, so its card is in the list.
            ApprovalFreeze(
              id: 'f1',
              reason: FreezeReason.overdue,
              loanId: 'a',
              assetName: 'Epson Projector',
              assetCode: 'PRJ-a',
              studentName: 'Maria Santos',
            ),
            // Returned late, so only the banner names it.
            ApprovalFreeze(
              id: 'f2',
              reason: FreezeReason.lateArrivalLimit,
              loanId: 'returned',
              assetName: 'HDMI Cable',
              assetCode: 'CBL-0230',
              studentName: 'Juan Cruz',
            ),
          ],
        );
      await pump(
        tester,
        FakeLoansRepository([
          openLoan('a', dueAt: now.subtract(const Duration(minutes: 5))),
        ]),
        approvals: approvals,
      );

      expect(find.text('Approvals frozen'), findsOneWidget);
      expect(
        find.text(
          'Technical staff must lift the freeze before you can approve.',
        ),
        findsOneWidget,
      );
      final banner = find.byKey(const Key('freeze-banner'));
      expect(
        find.descendant(of: banner, matching: find.text('Epson Projector')),
        findsNothing,
      );
      expect(
        find.descendant(of: banner, matching: find.text('HDMI Cable')),
        findsOneWidget,
      );
      expect(find.text('CBL-0230 · Borrowed by Juan Cruz'), findsOneWidget);
      // Declining is only offered on Pending Approvals.
      expect(find.textContaining('You can still decline'), findsNothing);
    });

    testWidgets('no banner while not frozen', (tester) async {
      await pump(tester, FakeLoansRepository());
      expect(find.text('Approvals frozen'), findsNothing);
      expect(find.text('History'), findsOneWidget);
    });

    group('a request the student has yet to confirm', () {
      const waiting = 'Waiting for the student to confirm';

      void put(WidgetTester tester, AwaitingConfirm request) =>
          ProviderScope.containerOf(tester.element(find.byType(MyLoansScreen)))
              .read(awaitingConfirmProvider.notifier)
              .put(request);

      testWidgets('shows as ongoing, even with no loans', (tester) async {
        await pump(tester, FakeLoansRepository());
        expect(find.text('No active loans'), findsOneWidget);

        put(tester, _ongoing(now));
        await tester.pump();
        expect(find.text('No active loans'), findsNothing);
        expect(find.text('Ongoing'), findsOneWidget);
        expect(find.text(waiting), findsOneWidget);
        expect(find.text('Epson Projector'), findsOneWidget);
        expect(find.text('PRJ-0012 · Juan Cruz'), findsOneWidget);
        expect(find.text('Computer Lab 2 (CL2)'), findsOneWidget);
        expect(find.text('At the counter kiosk · 1.5 h class'), findsOneWidget);
      });

      testWidgets('comes before the loans and names every item', (
        tester,
      ) async {
        await pump(
          tester,
          FakeLoansRepository([
            openLoan(
              'b',
              dueAt: now.subtract(const Duration(minutes: 5)),
              assetName: 'Laptop',
            ),
          ]),
        );
        put(
          tester,
          _ongoing(
            now,
            items: const [
              {'id': 'x', 'assetCode': 'PRJ-1', 'name': 'Projector'},
              {'id': 'y', 'assetCode': 'CBL-1', 'name': 'HDMI Cable'},
            ],
          ),
        );
        await tester.pump();

        final ongoing = find.text('Projector, HDMI Cable');
        expect(ongoing, findsOneWidget);
        expect(
          tester.getTopLeft(ongoing).dy,
          lessThan(tester.getTopLeft(find.text('Laptop')).dy),
        );
      });

      testWidgets('is never listed beside its own loan', (tester) async {
        final repo = await pump(tester, FakeLoansRepository());
        put(tester, _ongoing(now));
        await tester.pump();
        expect(find.text(waiting), findsOneWidget);

        // COMPLETED was missed, but resuming the app reloads My Loans.
        repo.loans = [openLoan('a', dueAt: now.add(const Duration(hours: 1)))];
        ProviderScope.containerOf(tester.element(find.byType(MyLoansScreen)))
            .invalidate(myLoansProvider);
        await tester.pump();
        await tester.pump();
        expect(find.text(waiting), findsNothing);
        expect(find.text('Due in 1 h 00 min'), findsOneWidget);
      });

      testWidgets('goes away by itself if its end was missed', (tester) async {
        await pump(tester, FakeLoansRepository());
        put(tester, _ongoing(now));
        await tester.pump();

        now = now.add(const Duration(seconds: 89));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text(waiting), findsOneWidget);

        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text(waiting), findsNothing);
        expect(find.text('No active loans'), findsOneWidget);
      });

      test('a wrong phone clock neither hides it nor keeps it for long', () {
        Duration shownFor(Object? expiresAt) =>
            _ongoing(now, expiresAt: expiresAt).hideAt.difference(now);
        String from(Duration d) => now.add(d).toUtc().toIso8601String();

        expect(
          shownFor(from(const Duration(hours: -1))),
          const Duration(seconds: 90),
        );
        expect(
          shownFor(from(const Duration(hours: 1))),
          const Duration(minutes: 5, seconds: 30),
        );
        expect(shownFor('junk'), const Duration(minutes: 5, seconds: 30));
      });
    });

    testWidgets('empty state', (tester) async {
      await pump(tester, FakeLoansRepository());
      expect(find.text('No active loans'), findsOneWidget);
    });

    testWidgets('an error offers a retry', (tester) async {
      final repo = FakeLoansRepository()
        ..error = const Failure('No connection.');
      await pump(tester, repo);
      expect(find.text("Couldn't load your loans"), findsOneWidget);
      expect(find.text('No connection.'), findsOneWidget);

      repo
        ..error = null
        ..loans = [openLoan('a', dueAt: now.add(const Duration(hours: 1)))];
      await tester.tap(find.text('Try again'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Due in 1 h 00 min'), findsOneWidget);
    });
  });

  group('a new session', () {
    late FakeLoansRepository repo;
    late ProviderContainer container;
    TokenNotifier token() => container.read(authTokenProvider.notifier);
    Future<List<String>> ids() async => [
      for (final l in (await container.read(myLoansProvider.future)).items)
        l.id,
    ];

    setUp(() {
      repo = FakeLoansRepository([
        openLoan('mine', dueAt: DateTime(2026, 11, 18, 12)),
      ]);
      container = ProviderContainer(
        overrides: [
          loansRepositoryProvider.overrideWithValue(repo),
          authTokenProvider.overrideWith(SignedInToken.new),
        ],
      );
      addTearDown(container.dispose);
    });

    test('signing out empties the list at once', () async {
      container.listen(myLoansProvider, (_, _) {});
      expect(await ids(), ['mine']);
      token().clear();
      final shown = container.read(myLoansProvider);
      expect(shown.value!.items, isEmpty);
      expect(shown.isLoading, isFalse);
    });

    test('paused on a hidden tab, with the sign-out read', () async {
      final screen = container.listen(myLoansProvider, (_, _) {});
      expect(await ids(), ['mine']);
      screen.close();
      repo.loans = [openLoan('theirs', dueAt: DateTime(2026, 11, 18, 12))];
      token().clear();
      // What App does at sign-out.
      container.read(myLoansProvider);
      token().set('someone-else');
      expect(container.read(myLoansProvider).value!.items, isEmpty);
      expect(await ids(), ['theirs']);
    });

    test('ongoing requests empty too, but not on a renewed token', () {
      final screen = container.listen(awaitingConfirmProvider, (_, _) {});
      container
          .read(awaitingConfirmProvider.notifier)
          .put(_ongoing(DateTime(2026, 11, 18, 10)));
      token().set('renewed-token');
      expect(container.read(awaitingConfirmProvider), hasLength(1));

      // Paused on a hidden tab, with the read App does at sign-out.
      screen.close();
      token().clear();
      container.read(awaitingConfirmProvider);
      token().set('someone-else');
      expect(container.read(awaitingConfirmProvider), isEmpty);
    });

    test('a renewed token does not reload', () async {
      container.listen(myLoansProvider, (_, _) {});
      expect(await ids(), ['mine']);
      token().set('renewed-token');
      await ids();
      expect(repo.listCalls, 1);
    });
  });
}
