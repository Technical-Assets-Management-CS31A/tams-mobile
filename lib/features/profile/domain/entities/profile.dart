import '../../../auth/domain/entities/user_role.dart';

/// The signed-in user's account, from `GET /auth/me`.
class Profile {
  const Profile({
    required this.id,
    required this.role,
    this.email,
    this.name,
    this.employeeNo,
    this.isEventCoordinator = false,
  });

  final String id;
  final UserRole role;

  /// Null when the server sends none, so the one saved at sign-in shows.
  final String? email;

  /// "First Last", or null when the account has no name.
  final String? name;
  final String? employeeNo;

  /// Can approve event loans as well as class loans.
  final bool isEventCoordinator;
}
