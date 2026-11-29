/// Where the backend pushes to (tams-backend `DeviceTokenEndpoints`): the
/// phones its users signed in on. A user with no token gets no pushes.
abstract interface class DeviceTokensRepository {
  /// Tells the backend to push the signed-in user's approval requests and
  /// notices to [token]. [platform] is `ANDROID` or `IOS`. A token the
  /// backend already has moves to whoever sends it, so a shared phone
  /// follows the last user.
  Future<void> register(String token, String platform);

  /// Stops pushes to [token] for the signed-in user. Removing a token that
  /// isn't theirs, or that is already gone, is fine.
  Future<void> unregister(String token);
}
