import '../../../auth/domain/entities/user.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../../domain/entities/profile.dart';

/// Parses the `UserDto` of `GET /auth/me` (tams-backend `UserDtos.cs`):
/// `{id, email, employeeNo, firstName, lastName, role, isEventCoordinator,
/// defaultRoomId, status, ...}`, not wrapped.
///
/// Throws [FormatException] without an id.
Profile parseProfile(Object? body) {
  if (body is! Map) {
    throw const FormatException('Profile is not an object.');
  }
  final id = _string(body['id']);
  if (id == null) throw const FormatException('Profile has no id.');
  return Profile(
    id: id,
    email: _string(body['email']) ?? '',
    role: UserRole.fromClaim(body['role']),
    name: fullName(body['firstName'], body['lastName']),
    employeeNo: _string(body['employeeNo']),
    isEventCoordinator: body['isEventCoordinator'] == true,
  );
}

String? _string(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;
