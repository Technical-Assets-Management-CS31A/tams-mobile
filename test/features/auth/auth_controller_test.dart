import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tams_mobile/core/network/dio_client.dart';
import 'package:tams_mobile/core/network/token_provider.dart';
import 'package:tams_mobile/core/storage/token_storage.dart';
import 'package:tams_mobile/features/auth/domain/entities/user_role.dart';
import 'package:tams_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:tams_mobile/features/notifications/presentation/controllers/device_token_sync.dart';

import '../../helpers/fake_http_adapter.dart';
import '../../helpers/login_fixtures.dart';
import '../../helpers/route_http_adapter.dart';

/// Secure storage that fails like a broken Android keystore.
class _BrokenStorage extends TokenStorage {
  _BrokenStorage() : super(const FlutterSecureStorage());

  bool failReads = false;
  bool failSave = false;
  bool failClear = false;
  bool cleared = false;

  @override
  Future<String?> readToken() async {
    if (failReads) throw PlatformException(code: 'BadPaddingException');
    return super.readToken();
  }

  @override
  Future<void> save({
    required String token,
    required String email,
    String? refreshToken,
    String? userId,
    String? role,
    String? name,
  }) async {
    if (failSave) throw PlatformException(code: 'KeyStoreException');
    return super.save(
      token: token,
      email: email,
      refreshToken: refreshToken,
      userId: userId,
      role: role,
      name: name,
    );
  }

  @override
  Future<void> clear() async {
    cleared = true;
    if (failClear) throw PlatformException(code: 'KeyStoreException');
    return super.clear();
  }
}

void main() {
  const storage = TokenStorage(FlutterSecureStorage());
  late DebugPrintCallback originalDebugPrint;

  ProviderContainer makeContainer(
    HttpClientAdapter adapter, {
    TokenStorage tokenStorage = storage,
  }) {
    final container = ProviderContainer(
      overrides: [tokenStorageProvider.overrideWithValue(tokenStorage)],
    );
    addTearDown(container.dispose);
    // Real Dio (with the auth interceptor), fake network.
    container.read(dioProvider).httpClientAdapter = adapter;
    // Keep the controller alive for the whole test.
    container.listen(authControllerProvider, (_, _) {});
    return container;
  }

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    // Silence the debug HTTP logger.
    originalDebugPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {};
  });

  tearDown(() => debugPrint = originalDebugPrint);

  group('session restore', () {
    test('starts logged out when nothing is stored', () async {
      final c = makeContainer(FakeHttpAdapter());

      expect(await c.read(authControllerProvider.future), isNull);
      expect(c.read(authTokenProvider), isNull);
    });

    test('restores a saved session with a valid token', () async {
      final token = fakeJwt(DateTime.now().add(const Duration(minutes: 10)));
      FlutterSecureStorage.setMockInitialValues({
        'auth_token': token,
        'auth_refresh_token': 'rt',
        'auth_email': 'a@b.com',
      });
      final c = makeContainer(FakeHttpAdapter());

      final user = await c.read(authControllerProvider.future);
      expect(user?.email, 'a@b.com');
      expect(user?.refreshToken, 'rt');
      expect(c.read(authTokenProvider), token);
    });

    test('restores the saved user id and role', () async {
      FlutterSecureStorage.setMockInitialValues({
        'auth_token': fakeJwt(DateTime.now().add(const Duration(minutes: 10))),
        'auth_email': 'a@b.com',
        'auth_user_id': 'user-9',
        'auth_role': 'TECH_STAFF',
      });
      final c = makeContainer(FakeHttpAdapter());

      final user = await c.read(authControllerProvider.future);
      expect(user?.id, 'user-9');
      expect(user?.role, UserRole.techStaff);
    });

    test('restores the saved name', () async {
      FlutterSecureStorage.setMockInitialValues({
        'auth_token': fakeJwt(DateTime.now().add(const Duration(minutes: 10))),
        'auth_email': 'a@b.com',
        'auth_name': 'Juan Dela Cruz',
      });
      final c = makeContainer(FakeHttpAdapter());

      final user = await c.read(authControllerProvider.future);
      expect(user?.name, 'Juan Dela Cruz');
    });

    test(
      'a session saved without them reads sub and role from the JWT',
      () async {
        FlutterSecureStorage.setMockInitialValues({
          'auth_token': fakeJwt(
            DateTime.now().add(const Duration(minutes: 10)),
            role: 'CUSTODIAN',
          ),
          'auth_email': 'a@b.com',
        });
        final c = makeContainer(FakeHttpAdapter());

        final user = await c.read(authControllerProvider.future);
        expect(user?.id, 'user-1');
        expect(user?.role, UserRole.custodian);
      },
    );

    test('an expired token is not restored and is cleared', () async {
      FlutterSecureStorage.setMockInitialValues({
        'auth_token': fakeJwt(
          DateTime.now().subtract(const Duration(minutes: 1)),
        ),
        'auth_email': 'a@b.com',
      });
      final c = makeContainer(FakeHttpAdapter());

      expect(await c.read(authControllerProvider.future), isNull);
      expect(c.read(authTokenProvider), isNull);
      expect(await storage.readToken(), isNull);
    });

    test('unreadable storage starts logged out and clears it', () async {
      final broken = _BrokenStorage()..failReads = true;
      final c = makeContainer(FakeHttpAdapter(), tokenStorage: broken);

      final result = await c.read(authControllerProvider.future);

      expect(result, isNull);
      expect(c.read(authControllerProvider).hasError, isFalse);
      expect(broken.cleared, isTrue);
    });
  });

  group('applyProfile', () {
    Future<ProviderContainer> signedIn({String role = 'INSTRUCTOR'}) async {
      FlutterSecureStorage.setMockInitialValues({
        'auth_token': fakeJwt(DateTime.now().add(const Duration(minutes: 10))),
        'auth_email': 'a@b.com',
        'auth_user_id': 'user-9',
        'auth_role': role,
        'auth_name': 'Juan',
      });
      final c = makeContainer(FakeHttpAdapter());
      await c.read(authControllerProvider.future);
      return c;
    }

    test('a new role and name replace the saved ones', () async {
      final c = await signedIn();

      await c
          .read(authControllerProvider.notifier)
          .applyProfile(
            id: 'user-9',
            role: UserRole.techStaff,
            name: 'Juan Dela Cruz',
          );

      final user = c.read(authControllerProvider).value;
      expect(user?.role, UserRole.techStaff);
      expect(user?.name, 'Juan Dela Cruz');
      expect(user?.email, 'a@b.com', reason: 'the rest is kept');
      expect(await storage.readRole(), 'TECH_STAFF');
      expect(await storage.readName(), 'Juan Dela Cruz');
    });

    group('renewing the token', () {
      Future<(ProviderContainer, RouteHttpAdapter)> withRefreshToken(
        FutureOr<Reply> Function(RequestOptions) refresh,
      ) async {
        FlutterSecureStorage.setMockInitialValues({
          'auth_token': fakeJwt(
            DateTime.now().add(const Duration(minutes: 10)),
          ),
          'auth_refresh_token': 'rt-1',
          'auth_email': 'a@b.com',
          'auth_user_id': 'user-9',
          'auth_role': 'CUSTODIAN',
          'auth_name': 'Juan',
        });
        final adapter = RouteHttpAdapter(refresh);
        final c = makeContainer(adapter);
        await c.read(authControllerProvider.future);
        return (c, adapter);
      }

      Reply renewed(RequestOptions r) =>
          ok({'accessToken': 'new-token', 'refreshToken': 'rt-2'});

      test('a new role renews the token before the tabs change', () async {
        final (c, adapter) = await withRefreshToken(renewed);
        final roles = <UserRole?>[];
        c.listen(authControllerProvider, (_, next) {
          // The new role must never be shown with the old token.
          final user = next.value;
          if (user?.role == UserRole.instructor) {
            expect(user?.token, 'new-token');
          }
          roles.add(user?.role);
        });

        await c
            .read(authControllerProvider.notifier)
            .applyProfile(
              id: 'user-9',
              role: UserRole.instructor,
              name: 'Juan',
            );

        expect(adapter.to('POST', '/auth/refresh').single.data, {
          'refreshToken': 'rt-1',
        });
        final user = c.read(authControllerProvider).value;
        expect(user?.role, UserRole.instructor);
        expect(user?.token, 'new-token');
        expect(c.read(authTokenProvider), 'new-token');
        expect(roles.last, UserRole.instructor);
      });

      test('a new name alone keeps the token', () async {
        final (c, adapter) = await withRefreshToken(renewed);

        await c
            .read(authControllerProvider.notifier)
            .applyProfile(
              id: 'user-9',
              role: UserRole.custodian,
              name: 'Juan Dela Cruz',
            );

        expect(adapter.requests, isEmpty);
        expect(c.read(authControllerProvider).value?.name, 'Juan Dela Cruz');
      });

      test('offline, the new role still applies', () async {
        final (c, _) = await withRefreshToken(offline);

        await c
            .read(authControllerProvider.notifier)
            .applyProfile(
              id: 'user-9',
              role: UserRole.instructor,
              name: 'Juan',
            );

        expect(c.read(authControllerProvider).value?.role, UserRole.instructor);
        expect(await storage.readRole(), 'INSTRUCTOR');
      });

      test('signing out during the renewal applies nothing', () async {
        final gate = Completer<Reply>();
        final (c, _) = await withRefreshToken((_) => gate.future);
        final auth = c.read(authControllerProvider.notifier);

        final applying = auth.applyProfile(
          id: 'user-9',
          role: UserRole.instructor,
          name: 'Juan',
        );
        await pumpEventQueue();
        await auth.logout();
        gate.complete(renewed(RequestOptions()));
        await applying;

        expect(c.read(authControllerProvider).value, isNull);
        expect(await storage.readRole(), isNull);
      });
    });

    test("another user's profile changes nothing", () async {
      final c = await signedIn();

      await c
          .read(authControllerProvider.notifier)
          .applyProfile(id: 'user-2', role: UserRole.admin, name: 'Someone');

      expect(c.read(authControllerProvider).value?.role, UserRole.instructor);
      expect(await storage.readRole(), 'INSTRUCTOR');
    });

    test('an unknown role or missing name keeps what we have', () async {
      final c = await signedIn(role: 'CUSTODIAN');

      await c
          .read(authControllerProvider.notifier)
          .applyProfile(id: 'user-9', role: UserRole.unknown, name: null);

      final user = c.read(authControllerProvider).value;
      expect(user?.role, UserRole.custodian);
      expect(user?.name, 'Juan');
    });

    test('does nothing while signed out', () async {
      final c = makeContainer(FakeHttpAdapter());
      await c.read(authControllerProvider.future);

      await c
          .read(authControllerProvider.notifier)
          .applyProfile(id: 'user-9', role: UserRole.admin, name: 'A');

      expect(c.read(authControllerProvider).value, isNull);
      expect(await storage.readRole(), isNull);
    });
  });

  group('login', () {
    test('saves the name with the session', () async {
      final c = makeContainer(
        FakeHttpAdapter(
          body: loginResponse(firstName: 'Juan', lastName: 'Dela Cruz'),
        ),
      );
      await c.read(authControllerProvider.future);

      await c.read(authControllerProvider.notifier).login('a@b.com', 'pw');

      expect(c.read(authControllerProvider).value?.name, 'Juan Dela Cruz');
      expect(await storage.readName(), 'Juan Dela Cruz');
    });

    test('success saves the tokens and logs in', () async {
      final c = makeContainer(
        FakeHttpAdapter(body: loginResponse(accessToken: 'jwt-3')),
      );
      await c.read(authControllerProvider.future);

      await c.read(authControllerProvider.notifier).login('a@b.com', 'pw');

      expect(c.read(authControllerProvider).value?.email, 'a@b.com');
      expect(c.read(authTokenProvider), 'jwt-3');
      expect(await storage.readToken(), 'jwt-3');
      expect(await storage.readRefreshToken(), 'refresh-token');
    });

    test('saves the user id and role with the session', () async {
      final c = makeContainer(
        FakeHttpAdapter(body: loginResponse(role: 'CUSTODIAN')),
      );
      await c.read(authControllerProvider.future);

      await c.read(authControllerProvider.notifier).login('a@b.com', 'pw');

      final user = c.read(authControllerProvider).value;
      expect(user?.id, loginUserId);
      expect(user?.role, UserRole.custodian);
      expect(await storage.readUserId(), loginUserId);
      expect(await storage.readRole(), 'CUSTODIAN');
    });

    test('invalid credentials set an error and stay logged out', () async {
      final c = makeContainer(FakeHttpAdapter(statusCode: 401));
      await c.read(authControllerProvider.future);

      await c.read(authControllerProvider.notifier).login('a@b.com', 'wrong');

      final state = c.read(authControllerProvider);
      expect(state.hasError, isTrue);
      expect(state.error.toString(), 'Incorrect email or password.');
      expect(c.read(authTokenProvider), isNull);
      expect(await storage.readToken(), isNull);
    });
  });

  test(
    'a storage failure on login shows a message and stays logged out',
    () async {
      final broken = _BrokenStorage()..failSave = true;
      final c = makeContainer(
        FakeHttpAdapter(body: loginResponse()),
        tokenStorage: broken,
      );
      await c.read(authControllerProvider.future);

      await c.read(authControllerProvider.notifier).login('a@b.com', 'pw');

      final state = c.read(authControllerProvider);
      expect(state.hasError, isTrue);
      expect(
        state.error.toString(),
        "Couldn't save your sign-in on this device. Please try again.",
      );
      expect(c.read(authTokenProvider), isNull);
      expect(broken.cleared, isTrue);
    },
  );

  test('logout signs out even if clearing storage fails', () async {
    final broken = _BrokenStorage();
    final c = makeContainer(
      FakeHttpAdapter(body: loginResponse()),
      tokenStorage: broken,
    );
    await c.read(authControllerProvider.future);
    await c.read(authControllerProvider.notifier).login('a@b.com', 'pw');

    broken.failClear = true;
    await c.read(authControllerProvider.notifier).logout();

    expect(c.read(authControllerProvider).value, isNull);
    expect(c.read(authControllerProvider).hasError, isFalse);
    expect(c.read(authTokenProvider), isNull);
  });

  test('logout clears the session', () async {
    final c = makeContainer(FakeHttpAdapter(body: loginResponse()));
    await c.read(authControllerProvider.future);
    await c.read(authControllerProvider.notifier).login('a@b.com', 'pw');

    await c.read(authControllerProvider.notifier).logout();

    expect(c.read(authControllerProvider).value, isNull);
    expect(c.read(authTokenProvider), isNull);
    expect(await storage.readToken(), isNull);
    expect(await storage.readRefreshToken(), isNull);
  });

  group('sign-out and push notifications', () {
    /// Signed in, with FCM's push ID already sent to the backend.
    Future<ProviderContainer> signedIn(RouteHttpAdapter adapter) async {
      final c = makeContainer(adapter);
      await c.read(authControllerProvider.future);
      await c.read(authControllerProvider.notifier).login('a@b.com', 'pw');
      c.read(deviceTokenSyncProvider)
        ..signedIn(loginUserId)
        ..tokenChanged('fid-1');
      return c;
    }

    Reply backend(RequestOptions r) =>
        r.path == '/auth/login' ? ok(loginResponse()) : ok();

    test('stops pushes to this phone before the session is cleared', () async {
      final adapter = RouteHttpAdapter(backend);
      final c = await signedIn(adapter);

      await c.read(authControllerProvider.notifier).logout();

      final sent = adapter.to('POST', '/device-tokens/unregister').single;
      expect(sent.data, {'token': 'fid-1'});
      expect(sent.headers['Authorization'], 'Bearer access-token');
      expect(c.read(authControllerProvider).value, isNull);
      expect(await storage.readToken(), isNull);
    });

    test('signs out even when the backend is unreachable', () async {
      final adapter = RouteHttpAdapter(backend);
      final c = await signedIn(adapter);
      adapter.reply = offline;

      await c.read(authControllerProvider.notifier).logout();

      expect(adapter.to('POST', '/device-tokens/unregister'), hasLength(1));
      expect(c.read(authControllerProvider).value, isNull);
      expect(c.read(authTokenProvider), isNull);
    });

    testWidgets("doesn't wait long for a slow backend", (tester) async {
      final adapter = RouteHttpAdapter(backend);
      late ProviderContainer c;
      await tester.runAsync(() async => c = await signedIn(adapter));
      final never = Completer<Reply>();
      adapter.reply = (_) => never.future;

      var done = false;
      unawaited(
        c.read(authControllerProvider.notifier).logout().then((_) {
          done = true;
        }),
      );
      await tester.pump(DeviceTokenSync.unregisterTimeout);
      await tester.pump();

      expect(done, isTrue);
      expect(c.read(authControllerProvider).value, isNull);
      // testWidgets checks this before tearDown would restore it.
      debugPrint = originalDebugPrint;
    });

    test('a second sign-out while one is running waits for it', () async {
      final adapter = RouteHttpAdapter(backend);
      final c = await signedIn(adapter);
      final gate = Completer<Reply>();
      adapter.reply = (_) => gate.future;
      final auth = c.read(authControllerProvider.notifier);

      final first = auth.logout();
      final second = auth.logout();
      await Future<void>.delayed(Duration.zero);
      gate.complete(ok());
      await Future.wait([first, second]);

      expect(adapter.to('POST', '/device-tokens/unregister'), hasLength(1));
      expect(c.read(authControllerProvider).value, isNull);
    });

    test('without a push ID, signs out without calling the backend', () async {
      final adapter = RouteHttpAdapter(backend);
      final c = makeContainer(adapter);
      await c.read(authControllerProvider.future);
      await c.read(authControllerProvider.notifier).login('a@b.com', 'pw');

      await c.read(authControllerProvider.notifier).logout();

      expect(adapter.requests.map((r) => r.path), ['/auth/login']);
    });
  });

  group('server rejects the token and the refresh token (401)', () {
    test('signs the user out and clears storage', () async {
      final adapter = FakeHttpAdapter(body: loginResponse());
      final c = makeContainer(adapter);
      await c.read(authControllerProvider.future);
      await c.read(authControllerProvider.notifier).login('a@b.com', 'pw');

      adapter
        ..statusCode = 401
        ..body = errorResponse('Unauthorized');
      await expectLater(
        c.read(dioProvider).get('/items'),
        throwsA(isA<DioException>()),
      );
      await pumpEventQueue();

      expect(adapter.lastRequest!.path, '/auth/refresh');
      expect(adapter.lastRequest!.data, {'refreshToken': 'refresh-token'});
      expect(c.read(authControllerProvider).value, isNull);
      expect(c.read(authTokenProvider), isNull);
      expect(await storage.readToken(), isNull);
    });
  });
}
