import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/brand.dart';
import '../../../../core/utils/clock.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../routing/locations.dart';
import '../../../approvals/domain/entities/awaiting_confirm.dart';
import '../../../approvals/domain/entities/pending_approval.dart';
import '../../../approvals/presentation/controllers/approvals_controller.dart';
import '../../../approvals/presentation/controllers/awaiting_confirm_controller.dart';
import '../../../approvals/presentation/widgets/freeze_banner.dart';
import '../../domain/entities/loan_detail.dart';
import '../controllers/loan_detail_provider.dart';
import '../widgets/awaiting_confirm_card.dart';
import '../widgets/loan_card.dart';
import '../widgets/loan_card_skeleton.dart';

/// My Loans (PRD 6.6, FR-2.5): the open loans I approved, each with its
/// live status (At Counter, In Transit, Verified in Room, Overdue) and a
/// countdown to when it is due back, grace included. Overdue and other
/// urgent loans come first, then the soonest due. The freeze banner shows
/// here too while my approvals are frozen, and History lists past loans.
///
/// Requests I approved that the student hasn't confirmed yet come before the
/// loans, as "Ongoing".
///
/// Not polled: live events (a new loan, a check-in at the room, a warning),
/// loan pushes and resuming the app reload it, and so does reconnecting to
/// the hub, in case events were missed (`LiveUpdates`).
class MyLoansScreen extends ConsumerStatefulWidget {
  const MyLoansScreen({super.key});

  @override
  ConsumerState<MyLoansScreen> createState() => _MyLoansScreenState();
}

class _MyLoansScreenState extends ConsumerState<MyLoansScreen> {
  /// Ticks the countdowns every second, only while there is one to show.
  Timer? _ticker;

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _tick(bool on) {
    if (on && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!on && _ticker != null) {
      _ticker!.cancel();
      _ticker = null;
    }
  }

  /// Reloads the loans, and the freezes for the banner.
  Future<void> _reload() async {
    await Future.wait([
      ref.refresh(myLoansProvider.future),
      ref.read(approvalsControllerProvider.notifier).refresh(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(myLoansProvider);
    final now = ref.watch(clockProvider)();
    final ongoing = ongoingRequests(
      ref.watch(awaitingConfirmProvider),
      state.value?.items ?? const [],
      now,
    );
    // Also takes an ongoing request off once it's stale.
    _tick(ongoing.isNotEmpty || (state.value?.items.isNotEmpty ?? false));
    // The freezes come with Pending Approvals (`GET /approvals/pending`).
    final approvals = ref.watch(approvalsControllerProvider).value;

    // White like the shell header above it, as on Approvals.
    return ColoredBox(
      color: Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (approvals != null && approvals.frozen) ...[
                  const SizedBox(height: 8),
                  FreezeBanner(
                    freezes: _unlisted(approvals.freezes, state.value?.items),
                  ),
                ],
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    key: const Key('loan-history'),
                    onPressed: () => context.push(loanHistoryLocation),
                    style: BrandButtons.inline(BrandColors.primary),
                    icon: const Icon(Icons.history_rounded, size: 18),
                    label: const Text('History'),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _body(state, ongoing, now)),
        ],
      ),
    );
  }

  /// The [freezes] whose loan isn't among [loans], so a loan listed below
  /// isn't named twice, but a returned one (the 4th late arrival) still is.
  static List<ApprovalFreeze> _unlisted(
    List<ApprovalFreeze> freezes,
    List<LoanDetail>? loans,
  ) {
    final listed = {...?loans?.map((l) => l.id)};
    return [
      for (final f in freezes)
        if (!listed.contains(f.loanId)) f,
    ];
  }

  Widget _body(
    AsyncValue<LoansPage> state,
    List<AwaitingConfirm> ongoing,
    DateTime now,
  ) {
    return switch (state) {
      AsyncValue(:final value?) => RefreshIndicator(
        color: BrandColors.primary,
        onRefresh: _reload,
        child: value.items.isEmpty && ongoing.isEmpty
            ? const _FillScrollable(
                child: EmptyState(
                  icon: Icons.inventory_2_outlined,
                  title: 'No active loans',
                  message:
                      'Items you approve for your students will be listed '
                      'here with a countdown to when they are due back.',
                ),
              )
            : _list(value, ongoing, now),
      ),
      // A retry keeps the old error while it reloads: show the skeleton.
      AsyncValue(:final error?, isLoading: false) => RefreshIndicator(
        color: BrandColors.primary,
        onRefresh: _reload,
        child: _FillScrollable(
          child: ErrorState(
            title: "Couldn't load your loans",
            error: error,
            onRetry: () => ref.invalidate(myLoansProvider),
          ),
        ),
      ),
      _ => const SkeletonList(
        item: LoanCardSkeleton(),
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
        spacing: 10,
      ),
    };
  }

  Widget _list(LoansPage page, List<AwaitingConfirm> ongoing, DateTime now) {
    final loans = sortForMyLoans(page.items, now);
    final hidden = page.total - loans.length;
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      itemCount: ongoing.length + loans.length + (hidden > 0 ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (index < ongoing.length) {
          final request = ongoing[index];
          return AwaitingConfirmCard(
            key: ValueKey('ongoing-${request.sessionId}'),
            request: request,
          );
        }
        final i = index - ongoing.length;
        if (i == loans.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              '$hidden more not shown',
              textAlign: TextAlign.center,
              style: brandText(12, color: BrandColors.faint),
            ),
          );
        }
        final loan = loans[i];
        return LoanCard(
          key: ValueKey(loan.id),
          loan: loan,
          now: now,
          onTap: () => context.push(myLoanLocation(loan.id)),
        );
      },
    );
  }
}

/// The [requests] still waiting for the student: not stale, and without a
/// loan in [loans]. Both only matter when the event that ended the request
/// was missed, e.g. while the phone was locked.
List<AwaitingConfirm> ongoingRequests(
  List<AwaitingConfirm> requests,
  List<LoanDetail> loans,
  DateTime now,
) {
  final onLoan = {for (final l in loans) ?l.assetId?.toLowerCase()};
  return [
    for (final r in requests)
      if (!r.isStale(now) && !r.assetIds.any(onLoan.contains)) r,
  ];
}

/// Overdue, missing and anomalous loans first, then the soonest due.
List<LoanDetail> sortForMyLoans(List<LoanDetail> loans, DateTime now) {
  int rank(LoanDetail l) => l.liveStatus(now).isUrgent ? 0 : 1;
  final far = DateTime.utc(9999);
  return [...loans]..sort((a, b) {
    final byRank = rank(a).compareTo(rank(b));
    if (byRank != 0) return byRank;
    return (a.dueAt ?? far).compareTo(b.dueAt ?? far);
  });
}

/// Fills the screen with [child] and still lets it be pulled to refresh.
class _FillScrollable extends StatelessWidget {
  const _FillScrollable({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: SizedBox(height: constraints.maxHeight, child: child),
    ),
  );
}
