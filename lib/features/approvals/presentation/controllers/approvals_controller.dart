import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/dio_client.dart';
import '../../../../core/network/token_provider.dart';
import '../../../../core/utils/clock.dart';
import '../../data/datasources/approvals_remote_datasource.dart';
import '../../data/repositories/approvals_repository_impl.dart';
import '../../domain/entities/pending_approval.dart';
import '../../domain/repositories/approvals_repository.dart';

final approvalsRepositoryProvider = Provider<ApprovalsRepository>(
  (ref) => ApprovalsRepositoryImpl(
    ApprovalsRemoteDataSource(
      ref.watch(dioProvider),
      now: ref.watch(clockProvider),
    ),
  ),
);

/// The rooms with a room station, the only rooms an approved item can be
/// sent to: it checks in at that room's station (the second tap), which is
/// how the system knows it reached the right room. From `GET /stations`,
/// fetched at most once every [maxAge], since the list polls every few
/// seconds and stations rarely change.
class StationRooms {
  StationRooms(this._repo, this._clock);

  static const maxAge = Duration(minutes: 1);

  final ApprovalsRepository _repo;
  final Clock _clock;

  Future<Set<String>?>? _rooms;
  DateTime? _fetchedAt;

  /// Ids of the rooms with a station, or null if they couldn't be fetched
  /// (e.g. no network, or the server won't list stations for this role).
  /// Never throws.
  Future<Set<String>?> get() {
    final now = _clock();
    final at = _fetchedAt;
    if (_rooms case final rooms?
        when at != null && now.difference(at) < maxAge) {
      return rooms;
    }
    _fetchedAt = now;
    return _rooms = _fetch();
  }

  Future<Set<String>?> _fetch() async {
    try {
      return await _repo.roomsWithStation();
    } catch (e) {
      debugPrint('Could not list the rooms with a station: $e');
      return null;
    }
  }
}

/// Fetched again for each session.
final stationRoomsProvider = Provider<StationRooms>((ref) {
  ref.watch(authTokenProvider.select((t) => t != null));
  return StationRooms(
    ref.watch(approvalsRepositoryProvider),
    ref.watch(clockProvider),
  );
});

/// Requests waiting for my decision, oldest first, from
/// `GET /approvals/pending`.
///
/// Requests whose 120 s run out stay in the list, shown as expired, until
/// they are dismissed, even across reloads (a new request's push reloads
/// the list, and the server leaves expired requests out).
///
/// Empty while signed out, so the next user never sees the previous one's
/// requests or freeze banner. A Riverpod-paused copy (its screen on a
/// hidden tab) only rebuilds when read, so the app also reads it at
/// sign-out (see `App`), as it does My Loans.
class ApprovalsController extends AsyncNotifier<PendingApprovals> {
  ApprovalsRepository get _repo => ref.read(approvalsRepositoryProvider);

  // Also runs again when a push invalidates the provider; [state] still
  // holds the previous list then.
  @override
  FutureOr<PendingApprovals> build() {
    final repo = ref.watch(approvalsRepositoryProvider);
    // Signed in or not, not the token itself: a renewed token mustn't
    // reload. Not async, so a sign-out empties the list at once.
    if (!ref.watch(authTokenProvider.select((t) => t != null))) {
      return PendingApprovals.empty;
    }
    return _load(repo);
  }

  /// Reloads the list, keeping the current one on screen meanwhile.
  /// Errors end up in [state]. Does nothing when signed out.
  Future<void> refresh() async {
    final token = ref.read(authTokenProvider);
    if (token == null) return;
    if (state.hasError) state = const AsyncLoading();
    final result = await AsyncValue.guard(() => _load(_repo));
    // Signed out (or in as someone else) meanwhile: build() has already
    // emptied the list, and these requests belong to the previous session.
    if (!ref.mounted || ref.read(authTokenProvider) != token) return;
    state = result;
  }

  /// The changes made on screen during each fetch still in flight.
  final _changesDuringLoad = <List<_Change>>{};

  /// Fetches the list, keeping the expired requests on screen.
  ///
  /// The server may have answered before it saw a decision made meanwhile,
  /// so the changes made on screen during the fetch (decided, dismissed,
  /// marked expired) are done again on what it returns.
  Future<PendingApprovals> _load(ApprovalsRepository repo) async {
    final clock = ref.read(clockProvider);
    // At the same time as the list. Never throws.
    final stationRooms = ref.read(stationRoomsProvider).get();
    final changes = <_Change>[];
    _changesDuringLoad.add(changes);
    PendingApprovals fresh;
    try {
      fresh = await repo.pending();
      // Unknown: every room the server offers stays, so approving still
      // works; the server checks the room either way.
      if (await stationRooms case final rooms?) fresh = fresh.onlyRooms(rooms);
    } finally {
      _changesDuringLoad.remove(changes);
    }
    // Disposed meanwhile: nobody sees this result, and ref can't be used.
    if (!ref.mounted) return fresh;
    // The list as it is now, not as it was before the fetch, so a card
    // dismissed meanwhile stays gone.
    final shown = state.value;
    var list = shown == null ? fresh : fresh.keepingExpired(shown, clock());
    for (final change in changes) {
      list = change(list);
    }
    return list;
  }

  /// Approves [id] for the chosen room and class length. Throws a
  /// [Failure] if the server refuses; the request stays unless it can't be
  /// decided any more.
  Future<void> approve(String id, ApprovalDecision decision) =>
      _decide(id, () => _repo.approve(id, decision));

  /// Declines [id]; the kiosk denies the borrow. Throws like [approve].
  Future<void> decline(String id) => _decide(id, () => _repo.decline(id));

  /// Takes an expired request off the list.
  void dismiss(String id) => _update((list) => list.without(id));

  Future<void> _decide(String id, Future<void> Function() call) async {
    try {
      await call();
    } on ApprovalFailure catch (f) {
      if (f.code == ApprovalFailure.expired) {
        // Keep it on screen as expired so the instructor sees why.
        final now = ref.read(clockProvider)();
        _update((list) => list.updating(id, (r) => r.expiredAt(now)));
      } else if (f.requestGone) {
        _update((list) => list.without(id));
      }
      rethrow;
    }
    _update((list) => list.without(id));
  }

  void _update(_Change change) {
    for (final changes in _changesDuringLoad) {
      changes.add(change);
    }
    final current = state.value;
    if (current != null) state = AsyncData(change(current));
  }
}

typedef _Change = PendingApprovals Function(PendingApprovals);

final approvalsControllerProvider =
    AsyncNotifierProvider<ApprovalsController, PendingApprovals>(
      ApprovalsController.new,
    );

/// How many requests in Pending Approvals can still be decided, for the
/// Approvals tab's badge. Zero until the list has loaded.
///
/// Approving, declining and reloading change the list, so this follows. A
/// request that times out stays in the list, shown as expired, without the
/// list changing, so this recounts itself when the next one runs out.
final pendingApprovalCountProvider = Provider<int>((ref) {
  final list = ref.watch(approvalsControllerProvider).value;
  if (list == null) return 0;
  final now = ref.watch(clockProvider)();
  var count = 0;
  DateTime? nextExpiry;
  for (final r in list.items) {
    if (r.isExpired(now)) continue;
    count++;
    if (nextExpiry == null || r.expiresAt.isBefore(nextExpiry)) {
      nextExpiry = r.expiresAt;
    }
  }
  if (nextExpiry != null) {
    final timer = Timer(nextExpiry.difference(now), ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }
  return count;
});
