import 'package:tams_mobile/features/notifications/domain/device_tokens_repository.dart';

/// Records what the app sent to `/device-tokens` instead of sending it.
class FakeDeviceTokensRepository implements DeviceTokensRepository {
  /// Thrown by [register] when set.
  Object? registerError;

  /// Thrown by [unregister] when set.
  Object? unregisterError;

  /// `(token, platform)` of each register call, including failed ones.
  final registered = <(String, String)>[];
  final unregistered = <String>[];

  @override
  Future<void> register(String token, String platform) async {
    registered.add((token, platform));
    if (registerError case final e?) throw e;
  }

  @override
  Future<void> unregister(String token) async {
    unregistered.add(token);
    if (unregisterError case final e?) throw e;
  }
}
