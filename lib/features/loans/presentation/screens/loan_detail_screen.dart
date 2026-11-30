import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/auth_headers.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/network/token_provider.dart';
import '../../../../core/theme/brand.dart';
import '../../../../core/utils/clock.dart';
import '../../../../core/utils/time_format.dart';
import '../../../../core/widgets/brand_app_bar.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../domain/entities/loan_detail.dart';
import '../controllers/loan_detail_provider.dart';

/// The loan an alert is about: who has which item, where it was sent, when
/// it is due, and what has happened to it so far.
///
/// In the login screen's flat style, like the loan cards: a brand header,
/// then white hairline cards for the item, its facts and its activity.
class LoanDetailScreen extends ConsumerWidget {
  const LoanDetailScreen({super.key, required this.loanId});

  final String loanId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(loanDetailProvider(loanId));
    Future<void> reload() => ref.refresh(loanDetailProvider(loanId).future);

    return BrandPage(
      title: state.value?.loanNo ?? 'Loan',
      subtitle: 'Loan details',
      body: switch (state) {
        AsyncValue(:final value?) => RefreshIndicator(
          color: BrandColors.primary,
          onRefresh: reload,
          child: _Body(loan: value, now: ref.watch(clockProvider)()),
        ),
        // A retry keeps the old error while it reloads: show the skeleton.
        AsyncValue(:final error?, isLoading: false) => ErrorState(
          title: "Couldn't load this loan",
          error: error,
          onRetry: () => ref.invalidate(loanDetailProvider(loanId)),
        ),
        _ => const Skeleton(child: _BodySkeleton()),
      },
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.loan, required this.now});

  final LoanDetail loan;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photo = loan.photoUrl;
    // Only a photo on the API's own host gets the token.
    final photoHeaders = authHeadersFor(
      photo,
      token: ref.watch(authTokenProvider),
      apiBaseUrl: ref.watch(dioProvider).options.baseUrl,
    );
    String at(DateTime t) => formatDateTime(t, now: now);

    final borrower = switch (loan) {
      LoanDetail(:final studentName?) => (
        'Student',
        studentName,
        [loan.studentNo, loan.sectionCode].nonNulls.join(' · '),
      ),
      LoanDetail(:final eventTitle?) => (
        'Event',
        eventTitle,
        loan.borrowerName ?? '',
      ),
      _ => null,
    };

    final facts = [
      if (borrower case (final label, final name, final sub))
        _Fact(
          icon: Icons.person_outline_rounded,
          label: label,
          value: name,
          sub: sub.isEmpty ? null : sub,
        ),
      if (loan.room case final room?)
        _Fact(
          icon: Icons.meeting_room_outlined,
          label: 'Room',
          value: room,
          sub: _custody(loan.custodyState),
        ),
      _Fact(
        icon: Icons.logout_rounded,
        label: 'Checked out',
        value: at(loan.checkedOutAt),
      ),
      if (loan.dueAt case final due?)
        _Fact(
          icon: Icons.event_outlined,
          label: 'Due',
          value: at(due),
          sub: loan.graceMinutes == null
              ? null
              : 'Includes ${loan.graceMinutes} min grace',
        ),
      if (loan.overdueAt case final t?)
        _Fact(
          icon: Icons.alarm_rounded,
          label: 'Overdue since',
          value: at(t),
          warn: true,
        ),
      if (loan.missingAt case final t?)
        _Fact(
          icon: Icons.report_outlined,
          label: 'Declared missing',
          value: at(t),
          warn: true,
        ),
      if (loan.returnedAt case final t?)
        _Fact(
          icon: Icons.assignment_return_outlined,
          label: 'Returned',
          value: at(t),
        ),
      if (loan.lateArrivalWarningNo case final no?)
        _Fact(
          icon: Icons.schedule_rounded,
          label: 'Late arrival warning',
          value: '#$no this term',
          warn: true,
        ),
    ];

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        _ItemCard(loan: loan, photo: photo, photoHeaders: photoHeaders),
        const SizedBox(height: 12),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, fact) in facts.indexed) ...[
                if (i > 0) const _Hairline(),
                fact,
              ],
            ],
          ),
        ),
        if (loan.ledger.isNotEmpty) ...[
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 10),
            child: Text(
              'Activity',
              style: brandText(15, weight: FontWeight.w700, ls: -0.2),
            ),
          ),
          _Panel(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              children: [
                for (final (i, entry) in loan.ledger.reversed.indexed)
                  _ActivityRow(
                    event: humanize(entry.event),
                    at: at(entry.occurredAt),
                    first: i == 0,
                    last: i == loan.ledger.length - 1,
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  static String? _custody(String? state) => switch (state) {
    'AWAITING_ARRIVAL' => 'Not checked in at the room yet',
    'VERIFIED' => 'Checked in at the room',
    'ANOMALY' => 'Not checked in at the room in time',
    _ => null,
  };
}

/// [_Body] still loading: the item card, four facts (borrower, room,
/// checked out, due) and three activity entries.
class _BodySkeleton extends StatelessWidget {
  const _BodySkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      primary: false,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        _Panel(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Bone(width: 44, height: 44, radius: 12),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BoneText(
                      brandText(
                        18,
                        weight: FontWeight.w700,
                      ).copyWith(height: 1.3),
                      widthFactor: 0.65,
                    ),
                    const SizedBox(height: 2),
                    BoneText(
                      brandText(13).copyWith(height: 1.35),
                      widthFactor: 0.4,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const BonePill(width: 60),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _FactSkeleton(sub: true),
              _Hairline(),
              _FactSkeleton(sub: true),
              _Hairline(),
              _FactSkeleton(),
              _Hairline(),
              _FactSkeleton(sub: true),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: BoneText(brandText(15, weight: FontWeight.w700), width: 64),
        ),
        const _Panel(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            children: [
              _ActivitySkeleton(first: true),
              _ActivitySkeleton(),
              _ActivitySkeleton(last: true),
            ],
          ),
        ),
      ],
    );
  }
}

/// A [_Fact] still loading.
class _FactSkeleton extends StatelessWidget {
  const _FactSkeleton({this.sub = false});

  final bool sub;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Bone(width: 36, height: 36, radius: 10),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BoneText(
                  brandText(13).copyWith(height: 1.35),
                  widthFactor: 0.3,
                ),
                const SizedBox(height: 2),
                BoneText(
                  brandText(14, weight: FontWeight.w600).copyWith(height: 1.35),
                  widthFactor: 0.6,
                ),
                if (sub) ...[
                  const SizedBox(height: 2),
                  BoneText(
                    brandText(12.5).copyWith(height: 1.35),
                    widthFactor: 0.45,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// An [_ActivityRow] still loading: the dot, joined to its neighbours, the
/// event and its time.
class _ActivitySkeleton extends StatelessWidget {
  const _ActivitySkeleton({this.first = false, this.last = false});

  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 16,
          child: Column(
            children: [
              Container(
                width: 2,
                height: 7,
                color: first ? Colors.transparent : BrandColors.line,
              ),
              const Bone.circle(10),
              Expanded(
                child: Container(
                  width: 2,
                  color: last ? Colors.transparent : BrandColors.line,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: last ? 0 : 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: BoneText(
                    brandText(
                      14,
                      weight: FontWeight.w600,
                    ).copyWith(height: 1.35),
                    widthFactor: 0.55,
                  ),
                ),
                const SizedBox(width: 12),
                BoneText(brandText(12.5).copyWith(height: 1.5), width: 72),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// White card with a hairline, as on the loan cards.
class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.padding, this.urgent = false});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  /// Red hairline, as on an overdue loan's card.
  final bool urgent;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: urgent
            ? BrandColors.error.withValues(alpha: 0.25)
            : BrandColors.line,
      ),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

class _Hairline extends StatelessWidget {
  const _Hairline();

  @override
  Widget build(BuildContext context) => const Divider(
    height: 1,
    thickness: 1,
    indent: 64,
    color: BrandColors.line,
  );
}

/// The item: a status-tinted tile, its name and code, the status pill, and
/// its photo when there is one.
class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.loan,
    required this.photo,
    required this.photoHeaders,
  });

  final LoanDetail loan;
  final String? photo;
  final Map<String, String>? photoHeaders;

  @override
  Widget build(BuildContext context) {
    final photo = this.photo;
    final (color, _) = statusChipColors(loan.status);
    return _Panel(
      urgent: loan.status == 'OVERDUE' || loan.status == 'MISSING',
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.inventory_2_outlined, size: 22, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      loan.assetName,
                      style: brandText(
                        18,
                        weight: FontWeight.w700,
                        ls: -0.4,
                      ).copyWith(height: 1.3),
                    ),
                    if (loan.assetCode.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        loan.assetCode,
                        style: brandText(
                          13,
                          color: BrandColors.muted,
                        ).copyWith(height: 1.35),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusChip(status: loan.status),
            ],
          ),
          if (photo != null) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: Image.network(
                  photo,
                  fit: BoxFit.cover,
                  headers: photoHeaders,
                  errorBuilder: (_, _, _) => const ColoredBox(
                    color: BrandColors.field,
                    child: Center(
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: BrandColors.faint,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One fact: an icon tile beside a column of the muted label, the bold
/// value under it, and an optional note under that. Red when [warn].
class _Fact extends StatelessWidget {
  const _Fact({
    required this.icon,
    required this.label,
    required this.value,
    this.sub,
    this.warn = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? sub;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final sub = this.sub;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: warn ? BrandColors.errorBg : BrandColors.field,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              icon,
              size: 18,
              color: warn ? BrandColors.error : BrandColors.muted,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: brandText(
                      13,
                      color: BrandColors.muted,
                    ).copyWith(height: 1.35),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: brandText(
                      14,
                      weight: FontWeight.w600,
                      color: warn ? BrandColors.error : BrandColors.ink,
                    ).copyWith(height: 1.35),
                  ),
                  if (sub != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      sub,
                      style: brandText(
                        12.5,
                        color: BrandColors.muted,
                      ).copyWith(height: 1.35),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One ledger entry on a timeline: a dot joined to its neighbours, the
/// event, and when it happened. The newest is first and in brand blue.
class _ActivityRow extends StatelessWidget {
  const _ActivityRow({
    required this.event,
    required this.at,
    required this.first,
    required this.last,
  });

  final String event;
  final String at;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 16,
            child: Column(
              children: [
                Container(
                  width: 2,
                  height: 7,
                  color: first ? Colors.transparent : BrandColors.line,
                ),
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: first ? BrandColors.primary : Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: first ? BrandColors.primary : BrandColors.faint,
                      width: 2,
                    ),
                  ),
                ),
                Expanded(
                  child: Container(
                    width: 2,
                    color: last ? Colors.transparent : BrandColors.line,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      event,
                      style: brandText(
                        14,
                        weight: first ? FontWeight.w600 : FontWeight.w500,
                      ).copyWith(height: 1.35),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    at,
                    style: brandText(
                      12.5,
                      color: BrandColors.muted,
                    ).copyWith(height: 1.5),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The foreground and background for a loan [status]: red when overdue or
/// missing, brand blue while active, grey once closed. Matches the loan
/// cards' pills.
(Color, Color) statusChipColors(String status) => switch (status) {
  'OVERDUE' || 'MISSING' => (BrandColors.error, BrandColors.errorBg),
  'ACTIVE' => (BrandColors.primary, BrandColors.primary.withValues(alpha: 0.1)),
  _ => (BrandColors.muted, BrandColors.field),
};

/// ACTIVE, OVERDUE, RETURNED, MISSING or CANCELLED, as a brand pill
/// coloured by urgency.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (color, background) = statusChipColors(status);
    return BrandPill(humanize(status), color: color, background: background);
  }
}

/// "LATE_ARRIVAL_WARNING" → "Late arrival warning".
String humanize(String code) {
  final words = code.toLowerCase().replaceAll('_', ' ').trim();
  return words.isEmpty ? code : words[0].toUpperCase() + words.substring(1);
}
