import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tams_mobile/core/theme/app_theme.dart';
import 'package:tams_mobile/core/widgets/skeleton.dart';
import 'package:tams_mobile/features/alerts/presentation/widgets/alert_tile.dart';
import 'package:tams_mobile/features/alerts/presentation/widgets/alert_tile_skeleton.dart';
import 'package:tams_mobile/features/approvals/presentation/widgets/approval_card.dart';
import 'package:tams_mobile/features/approvals/presentation/widgets/approval_card_skeleton.dart';
import 'package:tams_mobile/features/audit/presentation/widgets/room_card.dart';
import 'package:tams_mobile/features/audit/presentation/widgets/room_card_skeleton.dart';
import 'package:tams_mobile/features/loans/presentation/widgets/loan_card.dart';
import 'package:tams_mobile/features/loans/presentation/widgets/loan_card_skeleton.dart';

import '../../helpers/audit_fixtures.dart';
import '../../helpers/fake_alerts_repository.dart';
import '../../helpers/fake_approvals_repository.dart';
import '../../helpers/fake_loans_repository.dart';

void main() {
  final now = DateTime.now();

  /// Lays [real] out above [skeleton] at [width], and returns both heights.
  ///
  /// The test font draws every letter a full em wide, so the default width
  /// is wide enough that no line wraps that would fit on a phone.
  Future<(double, double)> heights(
    WidgetTester tester, {
    required Widget real,
    required Widget skeleton,
    double width = 1400,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 2000),
            textScaler: TextScaler.linear(textScale),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  KeyedSubtree(key: const Key('real'), child: real),
                  const SizedBox(height: 16),
                  KeyedSubtree(
                    key: const Key('skeleton'),
                    child: Skeleton(child: skeleton),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return (
      tester.getSize(find.byKey(const Key('real'))).height,
      tester.getSize(find.byKey(const Key('skeleton'))).height,
    );
  }

  final cards = <String, (Widget, Widget)>{
    'approval card': (
      ApprovalCard(
        request: approval('a'),
        now: now,
        onApprove: () {},
        onDecline: () {},
        onDismiss: () {},
      ),
      const ApprovalCardSkeleton(),
    ),
    'alert tile': (
      AlertTile(
        alert: alert(
          'a',
          title: 'Item not checked in',
          body:
              'Maria Santos (BSCS-3A) did not tap PRJ-0012 in at Computer '
              'Lab 1 within the transit window, so it was flagged for a '
              'follow up by the custodian.',
        ),
        now: now,
        onTap: () {},
      ),
      const AlertTileSkeleton(),
    ),
    'open loan card': (
      LoanCard(
        loan: openLoan('l1', dueAt: now.add(const Duration(hours: 2))),
        now: now,
      ),
      const LoanCardSkeleton(),
    ),
    'closed loan card': (
      LoanCard(
        loan: openLoan(
          'l1',
          dueAt: now.subtract(const Duration(hours: 1)),
          status: 'RETURNED',
          returnedAt: now.subtract(const Duration(hours: 2)),
        ),
        now: now,
      ),
      const LoanCardSkeleton(closed: true),
    ),
    'room card': (
      RoomCard(room: lab1, now: now, online: true),
      const RoomCardSkeleton(),
    ),
  };

  for (final MapEntry(key: name, value: (real, skeleton)) in cards.entries) {
    testWidgets('the $name skeleton is as tall as a typical $name', (
      tester,
    ) async {
      final (r, s) = await heights(tester, real: real, skeleton: skeleton);
      expect(s, moreOrLessEquals(r, epsilon: 0.5));
    });

    testWidgets('the $name skeleton fits a narrow phone with large text', (
      tester,
    ) async {
      await heights(
        tester,
        real: const SizedBox(),
        skeleton: skeleton,
        width: 320,
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a button bone without a width fills the row', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 300,
            child: Column(
              children: [
                BoneButton(height: 54),
                Row(children: [Expanded(child: BoneButton())]),
              ],
            ),
          ),
        ),
      ),
    );
    final bones = find.byType(Bone);
    expect(bones, findsNWidgets(2));
    for (final bone in bones.evaluate()) {
      expect(bone.size!.width, 300);
    }
  });

  testWidgets('bones hold still when animations are off', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Skeleton(child: Bone(width: 10, height: 10)),
        ),
      ),
    );
    // Would time out while the pulse repeats.
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
  });
}
