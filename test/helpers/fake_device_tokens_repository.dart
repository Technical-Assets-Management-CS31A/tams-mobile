import 'package:tams_mobile/features/notifications/domain/device_tokens_repository.dart';

/// Records what the app sent to `/device-tokens` instead of sending it.
class FakeDeviceTokensRepository implements DeviceTokensRepository {
  /// Thrown by [register] when set.
  Object? registerError;

  /// Thrown by [unregister] when set.
  Object? unregisterError;

  /// Awaited inside [register] / [unregister], after the call is recorded:
  /// e.g. to keep it in flight, or to renew the session meanwhile.
  Future<void> Function()? whileRegistering;
  Future<void> Function()? whileUnregistering;

  /// `(token, platform)` of each register call, including failed ones.
  final registered = <(String, String)>[];
  final unregistered = <String>[];

  @override
  Future<void> register(String token, String platform) async {
    registered.add((token, platform));
    await whileRegistering?.call();
    if (registerError case final e?) throw e;
  }

  @override
  Future<void> unregister(String token) async {
    unregistered.add(token);
    await whileUnregistering?.call();
    if (unregisterError case final e?) throw e;
  }
}
