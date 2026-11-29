import '../entities/profile.dart';

abstract class ProfileRepository {
  /// The signed-in user. Throws a `Failure` the screen can show.
  Future<Profile> me();
}
