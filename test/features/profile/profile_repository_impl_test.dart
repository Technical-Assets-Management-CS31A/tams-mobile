import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tams_mobile/core/errors/failures.dart';
import 'package:tams_mobile/features/auth/domain/entities/user_role.dart';
import 'package:tams_mobile/features/profile/data/repositories/profile_repository_impl.dart';

import '../../helpers/fake_http_adapter.dart';

/// `GET /api/auth/me` as `UserDto` serializes it (tams-backend
/// `UserDtos.cs`, `docs/API-SAMPLES.md`).
Map<String, Object?> meResponse({
  String? firstName = 'Juan',
  String? lastName = 'Dela Cruz',
  String role = 'INSTRUCTOR',
  String? employeeNo = 'EMP-0042',
  bool isEventCoordinator = true,
}) => {
  'id': '7aaf5da3-0000-4000-8000-000000000001',
  'email': 'instructor@tests.local',
  'employeeNo': employeeNo,
  'firstName': firstName,
  'lastName': lastName,
  'role': role,
  'isEventCoordinator': isEventCoordinator,
  'defaultRoomId': null,
  'status': 'ACTIVE',
  'createdAt': '2026-11-27T01:49:29.296225+00:00',
  'updatedAt': '2026-11-27T01:49:29.296225+00:00',
  'deletedAt': null,
  'authCards': null,
};

void main() {
  ProfileRepositoryImpl repoWith(FakeHttpAdapter adapter) =>
      ProfileRepositoryImpl(fakeDio(adapter));

  test('reads the signed-in user from GET /auth/me', () async {
    final adapter = FakeHttpAdapter(body: meResponse());
    final profile = await repoWith(adapter).me();

    expect(adapter.lastRequest!.method, 'GET');
    expect(adapter.lastRequest!.path, '/auth/me');
    expect(profile.id, '7aaf5da3-0000-4000-8000-000000000001');
    expect(profile.email, 'instructor@tests.local');
    expect(profile.name, 'Juan Dela Cruz');
    expect(profile.employeeNo, 'EMP-0042');
    expect(profile.role, UserRole.instructor);
    expect(profile.isEventCoordinator, isTrue);
  });

  test('empty names and employee number read as missing', () async {
    final adapter = FakeHttpAdapter(
      body: meResponse(firstName: ' ', lastName: '', employeeNo: ''),
    );
    final profile = await repoWith(adapter).me();

    expect(profile.name, isNull);
    expect(profile.employeeNo, isNull);
  });

  test('a missing or blank email reads as missing', () async {
    for (final email in [null, ' ']) {
      final body = meResponse()..['email'] = email;
      final profile = await repoWith(FakeHttpAdapter(body: body)).me();

      expect(profile.email, isNull, reason: 'email: $email');
    }
  });

  test('a body without an id is an unexpected response', () async {
    final adapter = FakeHttpAdapter(body: {'email': 'a@b.com'});

    await expectLater(
      repoWith(adapter).me(),
      throwsA(
        isA<Failure>().having(
          (f) => f.message,
          'message',
          'Something went wrong on our end. Please try again.',
        ),
      ),
    );
  });

  test('offline is a Failure with a message to show', () async {
    final adapter = FakeHttpAdapter(error: DioExceptionType.connectionError);

    await expectLater(
      repoWith(adapter).me(),
      throwsA(
        isA<Failure>().having(
          (f) => f.message,
          'message',
          contains("Can't reach the server"),
        ),
      ),
    );
  });
}
