import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The phone's notification sound, for pushes the app shows itself (those
/// that arrive while it is open). The OS plays it for the rest, from the
/// notification channel (see `MainActivity`). PRD 10.2: an instructor must
/// not miss an approval request because the banner was silent.
abstract interface class NotificationSound {
  /// Plays the sound once. Never throws: a silent banner beats none.
  Future<void> play();
}

/// Android only so far; elsewhere [play] does nothing.
class PlatformNotificationSound implements NotificationSound {
  const PlatformNotificationSound();

  static const _channel = MethodChannel('tams/notification_sound');

  @override
  Future<void> play() async {
    try {
      await _channel.invokeMethod<void>('play');
    } on MissingPluginException {
      // iOS (not set up yet) and tests.
    } on PlatformException catch (e) {
      debugPrint('Could not play the notification sound: $e');
    }
  }
}

final notificationSoundProvider = Provider<NotificationSound>(
  (ref) => const PlatformNotificationSound(),
);
