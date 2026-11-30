import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/network/auth_headers.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/network/token_provider.dart';
import '../../../../core/theme/brand.dart';
import '../../../../core/utils/clock.dart';
import '../../../../core/widgets/confirm_sheet.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../routing/app_router.dart';
import '../../domain/entities/pending_approval.dart';
import '../controllers/approval_takeover.dart';
import '../controllers/approvals_controller.dart';
import '../widgets/countdown.dart';
import '../widgets/student_avatar.dart';
import 'approvals_screen.dart';

/// One borrow request over the whole screen (FR-2.2, US-04): who is asking,
/// their checkout photo, every item, the time left, and the room and class
/// length to approve it with. Approve sends it as is; Decline asks first.
///
/// Opens by itself when a request arrives ([ApprovalTakeover]) or from its
/// push. Closing it without deciding leaves the request on the Approvals
/// tab. The request comes from Pending Approvals, which has its times on
/// the phone's clock; there is no endpoint for a single request.
class ApprovalRequestScreen extends ConsumerStatefulWidget {
  const ApprovalRequestScreen({super.key, required this.sessionId});

  /// The kiosk session the request is for.
  final String sessionId;

  @override
  ConsumerState<ApprovalRequestScreen> createState() =>
      _ApprovalRequestScreenState();
}

class _ApprovalRequestScreenState extends ConsumerState<ApprovalRequestScreen> {
  late final ApprovalTakeover _takeover;

  late DateTime _now = _clock();
  Timer? _ticker;
  Timer? _poll;
  bool _polling = false;

  /// A decision is on its way to the server.
  bool _busy = false;

  /// Decided: the request has left the list, but stays on screen while
  /// this one closes.
  bool _leaving = false;

  /// The request as last seen in the list.
  PendingApproval? _last;

  Room? _room;
  Duration? _classLength;

  Clock get _clock => ref.read(clockProvider);

  ApprovalsController get _controller =>
      ref.read(approvalsControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    _takeover = ref.read(approvalTakeoverProvider)..shown(widget.sessionId);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    // The Approvals tab stops polling while this covers it, so a request
    // decided or cancelled elsewhere still shows here.
    _poll = Timer.periodic(ApprovalsScreen.pollEvery, (_) => _pollServer());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _poll?.cancel();
    _takeover.closed(widget.sessionId);
    super.dispose();
  }

  void _tick() {
    if (!mounted) return;
    final shownAt = _now;
    _now = _clock();
    final request = _last;
    if (request != null && !request.isExpired(shownAt) && appInForeground) {
      setState(() {});
    }
  }

  Future<void> _pollServer() async {
    if (!mounted || _polling || _busy || _leaving || !appInForeground) return;
    if (ref.read(approvalsControllerProvider).value == null) return;
    _polling = true;
    try {
      await _controller.refresh();
    } finally {
      _polling = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(approvalsControllerProvider);
    final list = state.value;
    final found = list?.items
        .where((r) => r.id == widget.sessionId)
        .firstOrNull;
    if (found != null) {
      _last = found;
      // A reload can drop a room, e.g. once the rooms with a station are
      // known; the picker can't keep a room it no longer offers.
      if (_room case final room? when !found.roomOptions.contains(room)) {
        _room = null;
      }
      _room ??= found.defaultRoom;
      _classLength ??= found.defaultClassLength;
    }
    final request = found ?? (_leaving ? _last : null);

    final Widget body;
    if (request != null) {
      body = _RequestBody(
        request: request,
        now: _now,
        frozen: list?.frozen ?? false,
        photoHeaders: authHeadersFor(
          request.photoUrl,
          token: ref.watch(authTokenProvider),
          apiBaseUrl: ref.watch(dioProvider).options.baseUrl,
        ),
        busy: _busy || _leaving,
        room: _room,
        classLength: _classLength ?? request.defaultClassLength,
        onRoom: (room) => setState(() => _room = room),
        onClassLength: (length) => setState(() => _classLength = length),
        onApprove: () => _approve(request),
        onDecline: () => _decline(request),
        onClose: _close,
      );
    } else if (list == null && state.hasError) {
      body = _Bare(
        onClose: _close,
        child: ErrorState(
          title: "Couldn't load this request",
          error: state.error,
          onRetry: _controller.refresh,
        ),
      );
    } else if (list == null || state.isLoading) {
      // Also while a reload that may bring this request is under way.
      body = _Bare(onClose: _close, child: const _RequestSkeleton());
    } else {
      body = _Bare(
        onClose: _close,
        child: EmptyState(
          icon: Icons.task_alt_rounded,
          title: 'This request is no longer waiting',
          message:
              'It was already decided or cancelled, or its time ran out. '
              'Pending requests are on the Approvals tab.',
          action: FilledButton(
            key: const Key('request-gone-close'),
            onPressed: _close,
            style: BrandButtons.primary(),
            child: const Text('Close'),
          ),
        ),
      );
    }

    return PopScope(
      // Back must not leave a decision half sent. With nothing underneath
      // (opened from a push at launch), back goes to the Approvals tab
      // rather than out of the app.
      canPop: !_busy && Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _close();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(child: body),
        ),
      ),
    );
  }

  void _close() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      GoRouter.maybeOf(context)?.go(homeLocation);
    }
  }

  Future<void> _approve(PendingApproval request) async {
    final room = _room;
    final length = _classLength ?? request.defaultClassLength;
    if (room == null || _expiredMeanwhile(request)) return;
    final ok = await _send(
      () => _controller.approve(
        request.id,
        ApprovalDecision(room: room, classLength: length),
      ),
    );
    if (ok) {
      _leave(
        'Approved ${request.itemName} for ${request.studentName} · '
        '${room.name.isEmpty ? room.code : room.name}, '
        '${formatClassLength(length)}',
      );
    }
  }

  Future<void> _decline(PendingApproval request) async {
    final confirmed = await showConfirmSheet(
      context,
      title: 'Decline request?',
      message:
          "${request.studentName} won't be able to borrow "
          "${request.itemName}. This can't be undone.",
      confirmLabel: 'Decline',
      confirmKey: const Key('decline-confirm'),
      destructive: true,
    );
    if (!confirmed || !mounted || _expiredMeanwhile(request)) return;
    final ok = await _send(() => _controller.decline(request.id));
    if (ok) _leave('Declined request from ${request.studentName}');
  }

  /// True, with a message, if [request] ran out of time while the
  /// instructor was deciding. Nothing is sent: the kiosk already denied it.
  bool _expiredMeanwhile(PendingApproval request) {
    final now = _clock();
    if (!request.isExpired(now)) return false;
    setState(() => _now = now);
    _snack('This request timed out and the borrow was denied.');
    return true;
  }

  /// Runs [call] with the buttons busy; shows the error and returns false
  /// if it fails. The controller has already taken a request that can't be
  /// decided any more off the list, or marked it expired.
  Future<bool> _send(Future<void> Function() call) async {
    setState(() => _busy = true);
    try {
      await call();
      // Before the rebuild without the request, which would otherwise say
      // it is no longer waiting.
      _leaving = true;
      return true;
    } on Failure catch (f) {
      _snack(f.message);
      return false;
    } catch (_) {
      _snack(Failure.genericMessage);
      return false;
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _now = _clock();
        });
      }
    }
  }

  void _leave(String message) {
    if (!mounted) return;
    _snack(message);
    _close();
  }

  /// Shown on the screen underneath once this one closes.
  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// The request: header with the time left, the student, the items, the
/// room and class length, and Decline and Approve at the bottom.
class _RequestBody extends StatelessWidget {
  const _RequestBody({
    required this.request,
    required this.now,
    required this.frozen,
    required this.photoHeaders,
    required this.busy,
    required this.room,
    required this.classLength,
    required this.onRoom,
    required this.onClassLength,
    required this.onApprove,
    required this.onDecline,
    required this.onClose,
  });

  final PendingApproval request;
  final DateTime now;
  final bool frozen;
  final Map<String, String>? photoHeaders;
  final bool busy;
  final Room? room;
  final Duration classLength;
  final ValueChanged<Room> onRoom;
  final ValueChanged<Duration> onClassLength;
  final VoidCallback onApprove;
  final VoidCallback onDecline;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    // While a decision is on its way, the server's answer decides.
    final expired = request.isExpired(now) && !busy;
    final left = expired ? Duration.zero : request.timeLeft(now);
    final urgent = expired || left < urgentTimeLeft;
    final rooms = request.roomOptions;

    return Column(
      key: Key(expired ? 'request-expired' : 'request-pending'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TopBar(
          onClose: busy ? null : onClose,
          trailing: _TimeLeft(left: left, urgent: urgent),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: expired ? 0 : request.fractionLeft(now),
              minHeight: 6,
              color: urgent ? BrandColors.error : BrandColors.primary,
              backgroundColor: BrandColors.field,
              semanticsLabel: 'Time left to decide',
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Student(request: request, photoHeaders: photoHeaders),
                const SizedBox(height: 24),
                _Label(
                  request.items.length == 1
                      ? 'Wants to borrow'
                      : 'Wants to borrow ${request.items.length} items',
                ),
                _Items(items: request.items),
                const SizedBox(height: 20),
                const _Label('Destination room'),
                if (rooms.isEmpty)
                  Text(
                    'No room has a check-in station yet. Ask staff to set one up.',
                    style: brandText(14, color: BrandColors.error),
                  )
                else
                  _RoomPicker(
                    rooms: rooms,
                    room: room,
                    onChanged: expired || busy ? null : onRoom,
                  ),
                const SizedBox(height: 20),
                const _Label('Class length'),
                SegmentedButton<Duration>(
                  showSelectedIcon: false,
                  segments: [
                    for (final length in request.classLengthOptions)
                      ButtonSegment(
                        value: length,
                        label: Text(formatClassLength(length)),
                      ),
                  ],
                  selected: {classLength},
                  onSelectionChanged: expired || busy
                      ? null
                      : (s) => onClassLength(s.first),
                ),
                if (frozen && !expired) ...[
                  const SizedBox(height: 20),
                  const _Notice(
                    key: Key('request-frozen'),
                    icon: Icons.lock_outline_rounded,
                    title: 'Approvals frozen',
                    message:
                        'Technical staff must lift the freeze before you can '
                        'approve. You can still decline.',
                  ),
                ],
                if (expired) ...[
                  const SizedBox(height: 20),
                  const _Notice(
                    icon: Icons.timer_off_outlined,
                    title: 'Time ran out',
                    message: 'No decision in time, so the borrow was denied.',
                  ),
                ],
              ],
            ),
          ),
        ),
        _Actions(
          expired: expired,
          busy: busy,
          canApprove: !frozen && room != null,
          onApprove: onApprove,
          onDecline: onDecline,
          onClose: onClose,
        ),
      ],
    );
  }
}

/// The close button, a title, and [trailing] (the time left), like the
/// [BrandPage] header but without its hairline.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.onClose, this.trailing});

  final VoidCallback? onClose;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final trailing = this.trailing;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 16, 14),
      child: Row(
        children: [
          IconButton(
            key: const Key('request-close'),
            tooltip: 'Decide later',
            onPressed: onClose,
            style: IconButton.styleFrom(
              backgroundColor: BrandColors.field,
              foregroundColor: BrandColors.ink,
              fixedSize: const Size.square(40),
              minimumSize: const Size.square(40),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.close_rounded, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Borrow request',
                  style: brandText(17, weight: FontWeight.w700, ls: -0.3),
                ),
                Text(
                  'Waiting for your decision',
                  style: brandText(13, color: BrandColors.muted),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing],
        ],
      ),
    );
  }
}

/// "1:42 left" in a pill, red when under 30 s, or "Expired".
class _TimeLeft extends StatelessWidget {
  const _TimeLeft({required this.left, required this.urgent});

  final Duration left;
  final bool urgent;

  @override
  Widget build(BuildContext context) {
    final color = urgent ? BrandColors.error : BrandColors.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: urgent ? BrandColors.errorBg : color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            left <= Duration.zero
                ? Icons.timer_off_outlined
                : Icons.timer_outlined,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 6),
          Text(
            formatTimeLeft(left),
            style: brandText(
              15,
              weight: FontWeight.w700,
              color: color,
            ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
    );
  }
}

/// The checkout photo, large, with the student's name, number and section.
class _Student extends StatelessWidget {
  const _Student({required this.request, required this.photoHeaders});

  final PendingApproval request;
  final Map<String, String>? photoHeaders;

  @override
  Widget build(BuildContext context) {
    final details = [
      request.studentNumber,
      ?request.sectionCode,
    ].where((s) => s.isNotEmpty).join(' · ');
    return Column(
      children: [
        StudentAvatar(
          name: request.studentName,
          photoUrl: request.photoUrl,
          headers: photoHeaders,
          radius: 56,
        ),
        const SizedBox(height: 14),
        Text(
          request.studentName,
          textAlign: TextAlign.center,
          style: brandText(24, weight: FontWeight.w700, ls: -0.5),
        ),
        if (details.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            details,
            textAlign: TextAlign.center,
            style: brandText(14, color: BrandColors.muted),
          ),
        ],
      ],
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: brandText(13, weight: FontWeight.w600, color: BrandColors.muted),
    ),
  );
}

/// Every item in the checkout, with its asset tag.
class _Items extends StatelessWidget {
  const _Items({required this.items});

  final List<ApprovalItem> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: BrandColors.line),
      ),
      child: Column(
        children: [
          for (final (i, item) in items.indexed) ...[
            if (i > 0)
              const Divider(height: 1, thickness: 1, color: BrandColors.line),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: BrandColors.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.inventory_2_outlined,
                      size: 20,
                      color: BrandColors.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      item.name,
                      style: brandText(15, weight: FontWeight.w600),
                    ),
                  ),
                  if (item.assetCode.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      item.assetCode,
                      style: brandText(13, color: BrandColors.muted),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The destination room, pre-filled with the instructor's default room.
class _RoomPicker extends StatelessWidget {
  const _RoomPicker({
    required this.rooms,
    required this.room,
    required this.onChanged,
  });

  final List<Room> rooms;
  final Room? room;
  final ValueChanged<Room>? onChanged;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: color),
    );
    return DropdownButtonFormField<String>(
      key: const Key('request-room'),
      initialValue: room?.id,
      isExpanded: true,
      hint: Text('Pick a room', style: brandText(15, color: BrandColors.faint)),
      style: brandText(15),
      decoration: InputDecoration(
        filled: true,
        fillColor: BrandColors.field,
        prefixIcon: const Icon(
          Icons.meeting_room_outlined,
          size: 20,
          color: BrandColors.muted,
        ),
        border: border(Colors.transparent),
        enabledBorder: border(Colors.transparent),
        disabledBorder: border(Colors.transparent),
        focusedBorder: border(BrandColors.primary),
      ),
      items: [
        for (final r in rooms)
          DropdownMenuItem(
            value: r.id,
            child: Text(r.label, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged == null
          ? null
          : (id) => onChanged(rooms.firstWhere((r) => r.id == id)),
    );
  }
}

/// A tinted box with an icon, a bold [title] and a [message].
class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: BrandColors.errorBg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: BrandColors.error),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: brandText(
                    14,
                    weight: FontWeight.w700,
                    color: BrandColors.error,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  style: brandText(
                    13,
                    color: BrandColors.ink,
                  ).copyWith(height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Decline and Approve side by side, big enough to hit at once; Close
/// once time ran out.
class _Actions extends StatelessWidget {
  const _Actions({
    required this.expired,
    required this.busy,
    required this.canApprove,
    required this.onApprove,
    required this.onDecline,
    required this.onClose,
  });

  final bool expired;
  final bool busy;
  final bool canApprove;
  final VoidCallback onApprove;
  final VoidCallback onDecline;
  final VoidCallback onClose;

  static ButtonStyle _big(ButtonStyle style) => style.copyWith(
    textStyle: WidgetStatePropertyAll(brandText(16, weight: FontWeight.w600)),
  );

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: BrandColors.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
        child: expired
            ? FilledButton(
                key: const Key('request-done'),
                onPressed: onClose,
                style: _big(BrandButtons.primary(height: 56, radius: 14)),
                child: const Text('Close'),
              )
            : Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('request-decline'),
                      onPressed: busy ? null : onDecline,
                      style: _big(BrandButtons.danger(height: 56, radius: 14)),
                      icon: const Icon(Icons.close_rounded, size: 20),
                      label: const Text('Decline'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('request-approve'),
                      onPressed: busy || !canApprove ? null : onApprove,
                      style: _big(BrandButtons.primary(height: 56, radius: 14)),
                      icon: busy
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: BrandColors.faint,
                              ),
                            )
                          : const Icon(Icons.check_rounded, size: 20),
                      label: const Text('Approve'),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// The close button over [child], for the screen's other states.
class _Bare extends StatelessWidget {
  const _Bare({required this.onClose, required this.child});

  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _TopBar(onClose: onClose),
      Expanded(child: child),
    ],
  );
}

/// The request still loading: photo, name, items, pickers and buttons in
/// the same places.
class _RequestSkeleton extends StatelessWidget {
  const _RequestSkeleton();

  @override
  Widget build(BuildContext context) {
    return Skeleton(
      label: 'Loading request',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Bone(height: 6, radius: 999),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
              child: Column(
                children: [
                  const Bone.circle(112),
                  const SizedBox(height: 14),
                  Center(
                    child: BoneText(
                      brandText(24, weight: FontWeight.w700),
                      width: 180,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Center(child: BoneText(brandText(14), width: 140)),
                  const SizedBox(height: 24),
                  const Bone(height: 64, radius: 16),
                  const SizedBox(height: 20),
                  const Bone(height: 56, radius: 12),
                  const SizedBox(height: 20),
                  const Bone(height: 40, radius: 20),
                ],
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 14, 20, 16),
            child: Row(
              children: [
                Expanded(child: BoneButton(height: 56, radius: 14)),
                SizedBox(width: 12),
                Expanded(child: BoneButton(height: 56, radius: 14)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
