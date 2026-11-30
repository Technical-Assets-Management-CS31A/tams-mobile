import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// This install's push ID from FCM, kept across app runs. FCM may not
/// announce an ID it already gave in an earlier run, so without this a
/// sign-in after a restart would have nothing to send the backend. It
/// belongs to the install, not the user, so signing out keeps it.
class PushIdStorage {
  const PushIdStorage(this._storage);

  static const _key = 'push_installation_id';

  final FlutterSecureStorage _storage;

  /// The saved ID, or null. Never throws.
  Future<String?> read() async {
    try {
      return await _storage.read(key: _key);
    } catch (e) {
      debugPrint('Could not read the saved push ID: $e');
      return null;
    }
  }

  /// Never throws: the ID still works for this run without it.
  Future<void> save(String id) async {
    try {
      await _storage.write(key: _key, value: id);
    } catch (e) {
      debugPrint('Could not save the push ID: $e');
    }
  }
}

final pushIdStorageProvider = Provider<PushIdStorage>(
  (ref) => const PushIdStorage(FlutterSecureStorage()),
);
