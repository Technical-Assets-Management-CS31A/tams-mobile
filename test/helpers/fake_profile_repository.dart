import 'dart:async';

import 'package:tams_mobile/core/errors/failures.dart';
import 'package:tams_mobile/features/auth/domain/entities/user_role.dart';
import 'package:tams_mobile/features/profile/domain/entities/profile.dart';
import 'package:tams_mobile/features/profile/domain/repositories/profile_repository.dart';

/// `GET /auth/me` answering [profile], or failing with [error] when set.
class FakeProfileRepository implements ProfileRepository {
  FakeProfileRepository([Profile? profile])
    : profile = profile ?? testProfile();

  Profile profile;
  Object? error;
  int calls = 0;

  /// When set, each call waits for it before answering.
  Completer<void>? hold;

  @override
  Future<Profile> me() async {
    calls++;
    await hold?.future;
    if (error case final e?) throw e;
    return profile;
  }
}

/// The user the shell tests sign in as (`user-1`).
Profile testProfile({
  UserRole role = UserRole.admin,
  String? email = 'teacher@school.edu',
  String? name = 'Maria Santos',
  String? employeeNo = 'EMP-0042',
  bool isEventCoordinator = false,
}) => Profile(
  id: 'user-1',
  email: email,
  role: role,
  name: name,
  employeeNo: employeeNo,
  isEventCoordinator: isEventCoordinator,
);

const offlineFailure = Failure(
  "Can't reach the server. Check your internet connection.",
);
