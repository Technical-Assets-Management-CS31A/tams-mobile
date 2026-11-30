import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/dio_client.dart';
import '../../data/device_tokens_repository_impl.dart';
import '../../data/push_id_storage.dart';
import '../../domain/device_tokens_repository.dart';

final deviceTokensRepositoryProvider = Provider<DeviceTokensRepository>(
  (ref) => DeviceTokensRepositoryImpl(ref.watch(dioProvider)),
);

/// This phone's platform, as `POST /device-tokens` takes it.
String get devicePlatform =>
    defaultTargetPlatform == TargetPlatform.iOS ? 'IOS' : 'ANDROID';

/// Keeps the backend's list of phones to push to in step with who is signed
/// in here (FR-2.1). Until the backend has this phone's push ID, no pushes
/// reach it.
///
/// The ID is sent on every sign-in and app start, and again when FCM gives
/// a new one. It is saved on the phone ([PushIdStorage]), so it is sent
/// even when FCM doesn't announce it again after a restart. A failed call
/// changes nothing on screen: the next sign-in, session renewal, app start
/// or new ID tries again.
class DeviceTokenSync {
  DeviceTokenSync(this._ref) {
    _loaded = _load();
  }

  final Ref _ref;

  /// Signing out waits this long at most for the backend to drop the ID.
  static const unregisterTimeout = Duration(seconds: 3);

  /// This install's push ID from FCM. Kept across runs, so the next user to
  /// sign in on this phone gets it too.
  String? _token;

  /// Done once the ID saved by an earlier run, if any, is in [_token].
  late final Future<void> _loaded;

  /// The signed-in user, or null.
  String? _user;

  /// The ID and user the backend has, or is being sent.
  (String, String)? _sent;

  /// The register call in flight, if any. Signing out waits for it, so the
  /// backend can't get the unregister first.
  Future<void>? _sending;

  /// Between [unregister] and [signedOut]. A session renewed by the
  /// unregister call itself must not register the phone again.
  bool _signingOut = false;

  DeviceTokensRepository get _repo => _ref.read(deviceTokensRepositoryProvider);

  PushIdStorage get _storage => _ref.read(pushIdStorageProvider);

  Future<void> _load() async {
    final saved = await _storage.read();
    // An ID FCM gave meanwhile is newer.
    if (saved != null && saved.isNotEmpty) _token ??= saved;
  }

  /// FCM registered this install, or gave it a new ID.
  void tokenChanged(String token) {
    if (token != _token) unawaited(_storage.save(token));
    _token = token;
    unawaited(_send());
  }

  /// [user] (an id or email) is signed in. Calling it again for the same
  /// user, as a session renewal does, sends nothing new. Ignored while
  /// signing out.
  void signedIn(String user) {
    if (_signingOut) return;
    _user = user;
    unawaited(_send());
  }

  /// The session ended: after [unregister], or without it, e.g. the server
  /// rejected it. Without [unregister] the backend can't be told; the next
  /// user to sign in takes the ID over.
  void signedOut() {
    _signingOut = false;
    _user = null;
    _sent = null;
  }

  /// Stops pushes to this phone for the user signing out. Call it while the
  /// session is still valid: the backend only removes the caller's own ID.
  /// Call [signedOut] once the session is gone. Never throws, and gives up
  /// after [unregisterTimeout] so a slow network doesn't hold up signing out.
  Future<void> unregister() async {
    final sending = _sending;
    signedOut();
    _signingOut = true;
    try {
      await _unregisterSaved(after: sending).timeout(unregisterTimeout);
    } catch (e) {
      // The next sign-in on this phone moves the ID to that user.
      debugPrint('Could not stop push notifications for this phone: $e');
    }
  }

  Future<void> _unregisterSaved({Future<void>? after}) async {
    // Right after a restart the saved ID may still be loading.
    await _loaded;
    final token = _token;
    if (token == null) return;
    // Its result doesn't matter: the unregister undoes it either way.
    await after;
    await _repo.unregister(token);
  }

  Future<void> _send() async {
    await _loaded;
    final token = _token;
    final user = _user;
    if (token == null || user == null) return;
    final target = (token, user);
    if (_sent == target) return;
    _sent = target;
    await (_sending = _register(token, target));
  }

  /// Never throws.
  Future<void> _register(String token, (String, String) target) async {
    try {
      await _repo.register(token, devicePlatform);
    } catch (e) {
      // Never log the ID itself: it is a push credential.
      debugPrint('Could not register this phone for push notifications: $e');
      if (_sent == target) _sent = null;
    }
  }
}

final deviceTokenSyncProvider = Provider<DeviceTokenSync>(DeviceTokenSync.new);
