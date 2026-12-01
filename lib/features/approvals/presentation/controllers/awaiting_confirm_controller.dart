import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/token_provider.dart';
import '../../domain/entities/awaiting_confirm.dart';

/// The requests I approved that their students haven't confirmed yet,
/// newest first, for My Loans. Filled only by `approval.statusChanged`
/// (`LiveUpdates`), so it starts empty when the app does.
///
/// Empty while signed out, so one user never sees another's. Like My
/// Loans, it's read at sign-out for that (see `App`).
class AwaitingConfirmController extends Notifier<List<AwaitingConfirm>> {
  @override
  List<AwaitingConfirm> build() {
    // Signed in or not, not the token itself: a renewed token mustn't
    // empty the list.
    ref.watch(authTokenProvider.select((t) => t != null));
    return const [];
  }

  /// Adds [request], replacing an earlier one for the same session.
  void put(AwaitingConfirm request) => state = [
    request,
    for (final r in state)
      if (r.sessionId != request.sessionId) r,
  ];

  /// Takes the request for [sessionId] off the list, if it's there.
  void remove(String sessionId) {
    if (!state.any((r) => r.sessionId == sessionId)) return;
    state = [
      for (final r in state)
        if (r.sessionId != sessionId) r,
    ];
  }
}

final awaitingConfirmProvider =
    NotifierProvider<AwaitingConfirmController, List<AwaitingConfirm>>(
      AwaitingConfirmController.new,
    );
