import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/brand.dart';
import '../../../../core/utils/clock.dart';
import '../../../../core/widgets/brand_app_bar.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../routing/locations.dart';
import '../../domain/entities/loan_detail.dart';
import '../controllers/loan_history_controller.dart';
import '../widgets/loan_card.dart';
import '../widgets/loan_card_skeleton.dart';

/// Loan History (FR-2.5): every loan I approved, open or closed, newest
/// checkout first, with a status filter. Opened from My Loans.
class LoanHistoryScreen extends ConsumerWidget {
  const LoanHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(loanHistoryProvider);
    final controller = ref.read(loanHistoryProvider.notifier);
    final now = ref.watch(clockProvider)();
    final selected = state.value?.filter ?? controller.filter;

    return BrandPage(
      title: 'Loan history',
      subtitle: 'Every loan you approved',
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            // The pills' tap padding makes up the rest of the gap.
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                for (final (i, f) in LoanHistoryFilter.values.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _FilterPill(
                    key: ValueKey('history-filter-${f.name}'),
                    label: f.label,
                    selected: f == selected,
                    onTap: () => controller.select(f),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: switch (state) {
              AsyncValue(:final value?) => RefreshIndicator(
                color: BrandColors.primary,
                onRefresh: controller.refresh,
                child: value.items.isEmpty
                    ? _FillScrollable(
                        child: EmptyState(
                          icon: Icons.history,
                          title: value.filter == LoanHistoryFilter.all
                              ? 'No loans yet'
                              : 'No ${value.filter.label.toLowerCase()} loans',
                          message: value.filter == LoanHistoryFilter.all
                              ? 'Loans you approve will be listed here.'
                              : 'None of the loans you approved are '
                                    '${value.filter.label.toLowerCase()}. '
                                    'Try another filter.',
                        ),
                      )
                    : _list(context, value, now, controller),
              ),
              AsyncValue(:final error?) => RefreshIndicator(
                color: BrandColors.primary,
                onRefresh: controller.refresh,
                child: _FillScrollable(
                  child: ErrorState(
                    title: "Couldn't load your loan history",
                    error: error,
                    onRetry: controller.refresh,
                  ),
                ),
              ),
              _ => const SkeletonList(
                item: LoanCardSkeleton(closed: true),
                padding: EdgeInsets.all(16),
                spacing: 10,
              ),
            },
          ),
        ],
      ),
    );
  }

  Widget _list(
    BuildContext context,
    LoanHistory history,
    DateTime now,
    LoanHistoryController controller,
  ) {
    final loans = history.items;
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      itemCount: loans.length + (history.hasMore ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        if (i == loans.length && history.moreFailed) {
          return Center(
            child: TextButton.icon(
              key: const ValueKey('history-load-more-retry'),
              onPressed: controller.loadMore,
              style: BrandButtons.inline(BrandColors.primary),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text("Couldn't load more. Try again"),
            ),
          );
        }
        if (i == loans.length) {
          // Scrolled to the end: fetch the next page.
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => controller.loadMore(),
          );
          return const Skeleton(child: LoanCardSkeleton(closed: true));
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

/// A status filter in the brand's pill style: solid blue when selected,
/// grey otherwise.
class _FilterPill extends StatelessWidget {
  const _FilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const pillHeight = 36.0;
    return Semantics(
      button: true,
      selected: selected,
      // The pill looks 36px tall, but the strip above and below it takes
      // taps too, so the tap target is the full 48px.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: (kMinInteractiveDimension - pillHeight) / 2,
          ),
          child: Material(
            color: selected ? BrandColors.primary : BrandColors.field,
            borderRadius: BorderRadius.circular(999),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(999),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: pillHeight),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      label,
                      style: brandText(
                        13,
                        weight: FontWeight.w600,
                        color: selected ? Colors.white : BrandColors.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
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
