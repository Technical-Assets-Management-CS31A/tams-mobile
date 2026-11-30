import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/clock.dart';
import '../../../../routing/app_router.dart';
import '../../../../routing/locations.dart';
import '../../../../routing/pending_location.dart';
import '../../../auth/domain/entities/user.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../notifications/data/notification_sound.dart';
import '../../../splash/presentation/controllers/app_ready_provider.dart';
import 'approvals_controller.dart';

/// True while the app can be seen, including while the notification shade
/// is down (inactive).
bool get appInForeground => switch (WidgetsBinding.instance.lifecycleState) {
  AppLifecycleState.hidden ||
  AppLifecycleState.paused ||
  AppLifecycleState.detached => false,
  _ => true,
};

/// Opens each new borrow request over the whole screen, with the phone's
/// notification sound, so the instructor can approve or decline it at once
/// (FR-2.1, FR-2.2, PRD 10.2: a missed request costs the student their
/// 120 s).
///
/// It watches Pending Approvals instead of the hub and pushes themselves:
/// both already reload that list, and so do sign-in, coming back to the
/// app and the list's own polling. A request opens once per session. If it
/// is closed undecided, it stays on the Approvals tab. Requests that arrive
/// while one is open wait their turn. Nothing opens while the app is in the
/// background; the system notification covers that, and the next request
/// still waiting opens when the app comes back.
class ApprovalTakeover {
  ApprovalTakeover(this._ref);

  final Ref _ref;
  bool _started = false;

  /// Who is signed in, if they approve requests; otherwise null.
  String? _user;

  /// Requests already opened, or opened from their push, this session.
  final _seen = <String>{};

  ProviderSubscription<Object?>? _approvals;
  ChangeNotifier? _router;
  AppLifecycleListener? _lifecycle;
  Timer? _check;

  /// Starts following the session. Safe to call more than once.
  void start() {
    if (_started) return;
    _started = true;
    _ref
      ..listen(
        authControllerProvider,
        (_, auth) => _onUser(auth.value),
        fireImmediately: true,
      )
      ..listen(appReadyProvider, (_, _) => _schedule())
      // Cleared once sign-in opens the screen a tapped push asked for.
      ..listen(pendingLocationProvider, (_, _) => _schedule());
    // A request isn't opened on top of /login or /splash, so look again
    // once the router has left them.
    _router = _ref.read(routerProvider).routerDelegate..addListener(_schedule);
    _lifecycle = AppLifecycleListener(onResume: _schedule);
  }

  /// True while request [id] is on top of the screen.
  bool isShowing(String id) => _onTop == id;

  /// The user is opening request [id] from its push, so it mustn't open a
  /// second time by itself.
  void markSeen(String id) => _seen.add(id);

  /// The screen for request [id] opened, however it was opened.
  void shown(String id) => _seen.add(id);

  /// The screen for request [id] closed: the next request waiting opens.
  void closed(String id) => _schedule();

  /// The request whose screen is on top, if any. Read from the router, not
  /// from the screen: a request pushed from its notification, or opened by
  /// the pending location, is on top a frame before its screen is built.
  /// A request left under one opened over it is on top again once that one
  /// closes.
  String? get _onTop {
    final delegate = _ref.read(routerProvider).routerDelegate;
    if (delegate.currentConfiguration.isEmpty) return null;
    final top = delegate.state;
    final path = top.uri.path;
    if (path != approvalRequestRoot &&
        !path.startsWith('$approvalRequestRoot/')) {
      return null;
    }
    return top.pathParameters['sessionId'];
  }

  void _onUser(User? user) {
    final id = user != null && user.role.canApprove
        ? user.id ?? user.email
        : null;
    if (id != _user) {
      // A push tapped before the session was restored marked its request
      // for whoever signs in, so only forget them when someone leaves.
      if (_user != null) _seen.clear();
      _user = id;
    }
    if (id == null) {
      // Other roles never get requests, so their list isn't loaded.
      _approvals?.close();
      _approvals = null;
      return;
    }
    _approvals ??= _ref.listen(
      approvalsControllerProvider,
      (_, _) => _schedule(),
      fireImmediately: true,
    );
  }

  /// Looks for a request to open once the current frame and navigation are
  /// done. Provider listeners can fire during a build, where navigating
  /// isn't allowed.
  void _schedule() {
    if (!_started || _check != null) return;
    _check = Timer(Duration.zero, () {
      _check = null;
      _openNext();
    });
  }

  void _openNext() {
    if (_user == null || !appInForeground) return;
    if (!_ref.read(appReadyProvider).hasValue) return;
    if (_ref.read(pendingLocationProvider) != null) return;
    final router = _ref.read(routerProvider);
    final at = router.routerDelegate.currentConfiguration.uri.path;
    if (at == '/login' || at == '/splash') return;
    // One at a time: the next waits until this one closes.
    if (_onTop != null) return;

    final list = _ref.read(approvalsControllerProvider).value;
    if (list == null) return;
    final now = _ref.read(clockProvider)();
    for (final request in list.items) {
      if (request.isExpired(now) || _seen.contains(request.id)) continue;
      shown(request.id);
      // The OS would have played it had the app been in the background.
      unawaited(_ref.read(notificationSoundProvider).play());
      unawaited(router.push<void>(approvalRequestLocation(request.id)));
      return;
    }
  }

  void dispose() {
    _check?.cancel();
    _router?.removeListener(_schedule);
    _lifecycle?.dispose();
  }
}

final approvalTakeoverProvider = Provider<ApprovalTakeover>((ref) {
  final takeover = ApprovalTakeover(ref);
  ref.onDispose(takeover.dispose);
  return takeover;
});
