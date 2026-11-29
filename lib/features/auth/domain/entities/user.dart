import 'user_role.dart';

class User {
  final String email;

  /// JWT access token, sent as `Authorization: Bearer <token>`.
  final String token;

  /// Used to get a new access token once [token] expires.
  final String? refreshToken;

  final String? id;
  final UserRole role;

  /// First and last name, e.g. "Juan Dela Cruz". Null on sessions saved
  /// before the name was kept, until the profile is next loaded.
  final String? name;

  const User({
    required this.email,
    required this.token,
    this.refreshToken,
    this.id,
    this.role = UserRole.unknown,
    this.name,
  });

  User withToken(String token) => User(
    email: email,
    token: token,
    refreshToken: refreshToken,
    id: id,
    role: role,
    name: name,
  );

  User withProfile({required UserRole role, required String? name}) => User(
    email: email,
    token: token,
    refreshToken: refreshToken,
    id: id,
    role: role,
    name: name,
  );
}

/// "First Last" from the backend's `firstName` and `lastName`, either of
/// which may be missing. Null when both are.
String? fullName(Object? firstName, Object? lastName) {
  final name = [firstName, lastName]
      .whereType<String>()
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .join(' ');
  return name.isEmpty ? null : name;
}
