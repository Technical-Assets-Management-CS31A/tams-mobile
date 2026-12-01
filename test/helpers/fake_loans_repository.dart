import 'package:tams_mobile/core/errors/failures.dart';
import 'package:tams_mobile/features/loans/domain/entities/loan_detail.dart';
import 'package:tams_mobile/features/loans/domain/repositories/loans_repository.dart';

/// In-memory Loans API: [loans] are my open loans. Set [error] to make the
/// next calls fail.
class FakeLoansRepository implements LoansRepository {
  FakeLoansRepository([List<LoanDetail>? loans]) : loans = [...?loans];

  List<LoanDetail> loans;
  Object? error;
  int listCalls = 0;

  /// [myOpenLoans] waits for this when set, to keep a reload in flight.
  Future<void>? listGate;

  /// The ids asked for from `GET /loans/{id}`, in order.
  final detailCalls = <String>[];

  /// Loan History: every loan, open or closed, by `status`
  /// ([LoanHistoryFilter.status]); [loans] when unset.
  List<LoanDetail>? history;
  int historyPageSize = 25;

  /// The `total` Loan History reports; the matching loans when unset.
  int? historyTotal;
  final historyCalls = <(LoanHistoryFilter, int)>[];

  /// Awaited before each Loan History page is answered, to hold one open.
  Future<void> Function(LoanHistoryFilter filter, int page)? beforeHistory;

  @override
  Future<LoansPage> myOpenLoans() async {
    listCalls++;
    if (listGate case final gate?) await gate;
    if (error case final e?) throw e;
    return LoansPage(items: [...loans], total: loans.length);
  }

  @override
  Future<LoansPage> myLoanHistory({
    LoanHistoryFilter filter = LoanHistoryFilter.all,
    int page = 1,
  }) async {
    historyCalls.add((filter, page));
    await beforeHistory?.call(filter, page);
    if (error case final e?) throw e;
    final matching = [
      for (final l in history ?? loans)
        if (switch (filter.status) {
          null => true,
          'open' => l.isOpen,
          final s => l.status == s,
        })
          l,
    ];
    final start = (page - 1) * historyPageSize;
    return LoansPage(
      items: matching.skip(start).take(historyPageSize).toList(),
      total: historyTotal ?? matching.length,
      page: page,
    );
  }

  @override
  Future<LoanDetail> detail(String id) async {
    detailCalls.add(id);
    if (error case final e?) throw e;
    return loans.firstWhere(
      (l) => l.id == id,
      orElse: () => throw const Failure('This loan is no longer available.'),
    );
  }
}

/// An open loan of [assetName], due at [dueAt].
LoanDetail openLoan(
  String id, {
  required DateTime dueAt,
  String status = 'ACTIVE',
  String? custodyState = 'VERIFIED',
  String? assetStatus = 'IN_ROOM_VERIFIED',
  String assetName = 'Epson Projector',
  DateTime? transitDeadlineAt,
  int graceMinutes = 15,
  DateTime? returnedAt,
}) => LoanDetail(
  id: id,
  loanNo: 'L-$id',
  status: status,
  custodyState: custodyState,
  assetStatus: assetStatus,
  assetId: 'asset-$id',
  assetName: assetName,
  assetCode: 'PRJ-$id',
  studentName: 'Maria Santos',
  sectionCode: 'BSCS-3A',
  roomCode: 'CL1',
  roomName: 'Computer Lab 1',
  checkedOutAt: dueAt.subtract(const Duration(hours: 2)),
  transitDeadlineAt: transitDeadlineAt,
  classEndsAt: dueAt.subtract(Duration(minutes: graceMinutes)),
  graceMinutes: graceMinutes,
  dueAt: dueAt,
  returnedAt: returnedAt,
);
