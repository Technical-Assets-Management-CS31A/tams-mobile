import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/api_constants.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/network/token_provider.dart';
import '../../../../core/utils/clock.dart';
import '../../../../core/utils/jwt.dart';
import '../../../alerts/presentation/controllers/alerts_controller.dart';
import '../../../approvals/data/models/awaiting_confirm_model.dart';
import '../../../approvals/presentation/controllers/approvals_controller.dart';
import '../../../approvals/presentation/controllers/awaiting_confirm_controller.dart';
import '../../../loans/presentation/controllers/loan_detail_provider.dart';
import '../../data/live_connection.dart';

/// The hub's path, from the API's root (tams-backend `Program.cs`).
const liveHubPath = '/hubs/live';

/// The PRD 6.4 events the hub sends to an instructor's own group
/// (`user:{id}`). `loan.created` and `asset.statusChanged` come for loans I
/// approved (or coordinate, for event loans), so a check-in at the room
/// shows at once. Staff (ADMIN, TECH_STAFF, CUSTODIAN) also join `staff`,
/// which gets both for every item and loan, so the ones about other
/// people's loans are skipped. `approval.statusChanged` follows a request I
/// was asked about, and goes to nobody else.
const liveEvents = [
  'approval.requested',
  'approval.statusChanged',
  'loan.created',
  'asset.statusChanged',
  'instructor.frozen',
  'instructor.unfrozen',
  'warning.issued',
  'anomaly.raised',
  'anomaly.resolved',
  'loan.overdue',
];

/// Keeps the app connected to the real-time hub while signed in (PRD 6.1),
/// and reloads the list an event is about: a new request shows on Pending
/// Approvals, a freeze on the banner, a new loan or a check-in on My Loans,
/// a warning on Alerts and My Loans, within a second.
///
/// `approval.statusChanged` also shows an approved request on My Loans until
/// the student confirms it, as no list has it yet.
///
/// Only updates data; pushes are what the user sees and taps
/// ([PushNotifications]), so an event never shows twice. A new request in
/// the reloaded list opens over the whole screen (`ApprovalTakeover`). In the
/// background the OS drops the socket and pushes take over (PRD 6.4).
class LiveUpdates {
  LiveUpdates(this._ref);

  final Ref _ref;

  /// How long to wait before connecting again after the hub gave up.
  static const retryEvery = Duration(seconds: 30);

  /// A token this close to expiry is renewed before connecting.
  static const _renewWithin = Duration(seconds: 30);

  bool _started = false;
  LiveConnection? _connection;
  final _subscriptions = <StreamSubscription<Object?>>[];
  Timer? _retry;

  /// Who [_connection] is for: the token's `sub`, or the token itself.
  String? _user;

  /// The token's `sub`, if it has one: the user id loan events name.
  String? _sub;

  /// Bumped on every connect and disconnect, so a slow start that finishes
  /// after a sign-out is dropped.
  int _generation = 0;

  /// True once a connection for this user failed to start or was lost.
  /// Events may have been missed since the lists loaded, so the next
  /// connection that comes up reloads them.
  bool _missedEvents = false;

  /// Starts following the session. Safe to call more than once.
  void start() {
    if (_started) return;
    _started = true;
    _ref.listen(
      authTokenProvider,
      (_, token) => _onToken(token),
      fireImmediately: true,
    );
  }

  /// The app is back in the foreground: connect now if the hub was lost,
  /// instead of waiting for the next retry.
  void resume() {
    if (_user != null && _retry != null) _connect();
  }

  void _onToken(String? token) {
    if (token == null) {
      _disconnect();
      _user = null;
      _sub = null;
      _missedEvents = false;
      return;
    }
    final sub = jwtClaims(token)?['sub'];
    final user = sub is String && sub.isNotEmpty ? sub : token;
    // A renewed token for the same user keeps the open connection.
    if (user == _user && _connection != null) return;
    _disconnect();
    if (user != _user) _missedEvents = false;
    _user = user;
    _sub = sub is String && sub.isNotEmpty ? sub : null;
    _connect();
  }

  Future<void> _connect() async {
    _disconnect();
    final generation = _generation;
    final base = Uri.parse(_ref.read(dioProvider).options.baseUrl);
    final connection = _ref.read(liveConnectionFactoryProvider)(
      base.resolve(liveHubPath),
      events: liveEvents,
      accessToken: _accessToken,
    );
    _connection = connection;
    _subscriptions
      ..add(connection.events.listen(_onEvent))
      ..add(connection.reconnected.listen((_) => _reloadAll()))
      ..add(connection.closed.listen((_) => _lost(generation)));
    try {
      await connection.start();
    } catch (e) {
      debugPrint('Live updates unavailable: $e');
      _lost(generation);
      return;
    }
    if (generation != _generation) return;
    if (_missedEvents) {
      _missedEvents = false;
      _reloadAll();
    }
  }

  /// The hub reads the JWT from the URL and refuses an expired one, so an
  /// old token is renewed first: any API call does that, through the Dio
  /// interceptor.
  Future<String> _accessToken() async {
    var token = _ref.read(authTokenProvider);
    final expiry = token == null ? null : jwtExpiry(token);
    final now = _ref.read(clockProvider)();
    if (expiry != null && expiry.isBefore(now.add(_renewWithin))) {
      await _ref.read(dioProvider).get<Object?>(ApiConstants.mePath);
      token = _ref.read(authTokenProvider);
    }
    if (token == null) throw StateError('Signed out.');
    return token;
  }

  void _lost(int generation) {
    if (generation != _generation) return;
    _missedEvents = true;
    if (_retry != null) return;
    _retry = Timer(retryEvery, () {
      _retry = null;
      if (generation == _generation) _connect();
    });
  }

  void _disconnect() {
    _generation++;
    _retry?.cancel();
    _retry = null;
    for (final s in _subscriptions) {
      s.cancel();
    }
    _subscriptions.clear();
    final connection = _connection;
    _connection = null;
    if (connection != null) {
      unawaited(
        connection.stop().catchError(
          (Object e) => debugPrint('Could not close live updates: $e'),
        ),
      );
    }
  }

  void _onEvent(LiveEvent event) {
    switch (event.name) {
      case 'approval.requested':
      // The freeze banner comes with the pending list.
      case 'instructor.frozen' || 'instructor.unfrozen':
        _ref.invalidate(approvalsControllerProvider);
      case 'approval.statusChanged':
        _onApprovalStatus(event.data);
      // A new loan, or its item moved (At Counter, In Transit, Verified in
      // Room). `asset.statusChanged` names only the item, not the loan, so
      // the whole list is reloaded.
      case 'loan.created' || 'asset.statusChanged':
        if (_aboutMyLoans(event)) _reloadLoans();
      default:
        // Warnings, anomalies and overdue loans: a new alert, a loan's live
        // status changed, and maybe a freeze, in case `instructor.frozen`
        // doesn't come with it.
        _reloadAll();
    }
  }

  /// Shows a request I approved on My Loans while the student has yet to
  /// confirm it, and takes it off once its session ends.
  void _onApprovalStatus(Map<String, Object?> data) {
    final ongoing = _ref.read(awaitingConfirmProvider.notifier);
    final sessionId = data['sessionId'];
    if (sessionId is! String) return;
    switch (data['status']) {
      case 'AWAITING_CONFIRM':
        final request = parseAwaitingConfirm(
          data,
          receivedAt: _ref.read(clockProvider)(),
        );
        if (request != null) ongoing.put(request);
      case 'COMPLETED':
        unawaited(_replaceWithLoans(sessionId));
      case 'DECLINED' || 'CANCELLED' || 'EXPIRED' || 'FAILED':
        ongoing.remove(sessionId);
    }
  }

  /// Reloads My Loans, and only then takes the confirmed request off, so
  /// its new loans take its place without a gap.
  Future<void> _replaceWithLoans(String sessionId) async {
    _reloadLoans();
    try {
      await _ref.read(myLoansProvider.future);
    } catch (e) {
      // My Loans shows the error; the request is over either way.
      debugPrint('Could not load the confirmed loans: $e');
    }
    if (!_ref.mounted) return;
    _ref.read(awaitingConfirmProvider.notifier).remove(sessionId);
  }

  /// False only when [event] is plainly about someone else's loan, as the
  /// `staff` group's are: a new loan someone else approved, or an item
  /// that isn't on My Loans. When in doubt, true.
  bool _aboutMyLoans(LiveEvent event) {
    final data = event.data;
    // Ids are GUIDs; compare them in one case.
    bool same(String? a, String b) => a?.toLowerCase() == b.toLowerCase();
    if (event.name == 'loan.created') {
      final me = _sub;
      final ids = [
        data['approvedByUserId'],
        data['coordinatorUserId'],
      ].whereType<String>();
      return me == null || ids.isEmpty || ids.any((id) => same(me, id));
    }
    final assetId = data['assetId'];
    final loans = _ref.read(myLoansProvider);
    // While My Loans loads, the request may predate the change.
    if (assetId is! String || loans.isLoading || !loans.hasValue) return true;
    return loans.requireValue.items.any(
      (l) => l.assetId == null || same(l.assetId, assetId),
    );
  }

  void _reloadAll() {
    _ref
      ..invalidate(approvalsControllerProvider)
      ..invalidate(alertsControllerProvider);
    _reloadLoans();
  }

  /// My Loans, and any loan detail on screen: events don't always say
  /// which loan changed, and a closed detail isn't kept, so all are reloaded.
  void _reloadLoans() {
    _ref
      ..invalidate(myLoansProvider)
      ..invalidate(loanDetailProvider);
  }

  void dispose() {
    _disconnect();
  }
}

final liveUpdatesProvider = Provider<LiveUpdates>((ref) {
  final live = LiveUpdates(ref);
  ref.onDispose(live.dispose);
  return live;
});
