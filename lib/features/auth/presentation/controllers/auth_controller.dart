import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tams_mobile/features/auth/data/datasources/auth_remote_datasource.dart';
import 'package:tams_mobile/features/auth/data/repositories/auth_repository_impl.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/network/token_provider.dart';
import '../../../../core/network/token_refresher.dart';
import '../../../../core/storage/token_storage.dart';
import '../../../../core/utils/jwt.dart';
import '../../../notifications/presentation/controllers/device_token_sync.dart';
import '../../domain/entities/user.dart';
import '../../domain/entities/user_role.dart';
import '../../domain/repositories/auth_repository.dart';
import '../../domain/usecases/login_usecase.dart';

// ---- dependency providers ----
final authRemoteDataSourceProvider = Provider<AuthRemoteDataSource>(
  (ref) => AuthRemoteDataSource(ref.watch(dioProvider)),
);

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepositoryImpl(ref.watch(authRemoteDataSourceProvider)),
);

final loginUseCaseProvider = Provider<LoginUseCase>(
  (ref) => LoginUseCase(ref.watch(authRepositoryProvider)),
);

// ---- state ----
/// null = logged out, User = logged in.
class AuthController extends AsyncNotifier<User?> {
  @override
  Future<User?> build() async {
    // The Dio interceptor clears the token when the server answers 401.
    ref.listen(authTokenProvider, (_, token) {
      final user = state.value;
      if (user == null) return;
      if (token == null) {
        _endSession();
      } else if (token != user.token) {
        state = AsyncData(user.withToken(token));
      }
    });
    return _restoreSession();
  }

  /// Restores the saved session on app start, if there is a usable one.
  Future<User?> _restoreSession() async {
    final storage = ref.read(tokenStorageProvider);
    final User? saved;
    try {
      final token = await storage.readToken();
      final email = await storage.readEmail();
      final claims = token == null ? null : jwtClaims(token);
      final role = UserRole.fromClaim(await storage.readRole());
      saved = (token == null || email == null)
          ? null
          : User(
              email: email,
              token: token,
              refreshToken: await storage.readRefreshToken(),
              id: await storage.readUserId() ?? _string(claims?['sub']),
              role: role == UserRole.unknown
                  ? UserRole.fromClaim(claims?['role'])
                  : role,
              name: await storage.readName(),
            );
    } catch (e) {
      // e.g. Android keystore reset after a backup restore: the saved
      // entries can't be decrypted any more. Start fresh.
      debugPrint('Could not read the saved session: $e');
      await _clearStorage();
      return null;
    }
    if (saved == null) return null;

    final expiry = jwtExpiry(saved.token);
    final expired = expiry != null && !expiry.isAfter(DateTime.now());
    if (expired && saved.refreshToken == null) {
      await _clearStorage();
      return null;
    }

    ref.read(authTokenProvider.notifier).set(saved.token);
    return saved;
  }

  Future<void> login(String email, String password) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final user = await ref.read(loginUseCaseProvider)(email, password);
      try {
        await ref
            .read(tokenStorageProvider)
            .save(
              token: user.token,
              email: user.email,
              refreshToken: user.refreshToken,
              userId: user.id,
              role: user.role == UserRole.unknown ? null : user.role.claim,
              name: user.name,
            );
      } catch (e) {
        // e.g. a keystore error on Android or Keychain error on iOS. Remove any
        // half-written entries and stay logged out.
        debugPrint('Could not save the session: $e');
        await _clearStorage();
        throw const Failure(
          "Couldn't save your sign-in on this device. Please try again.",
        );
      }
      ref.read(authTokenProvider.notifier).set(user.token);
      return user;
    });
  }

  /// Takes the role and name from `GET /auth/me` for user [id], since an
  /// admin may have changed them since sign-in. A new role changes the tabs
  /// once the token is renewed, since the backend may authorise by the
  /// token's role claim. Ignored when another user has signed in meanwhile,
  /// and an unknown role keeps the one we have.
  Future<void> applyProfile({
    required String id,
    required UserRole role,
    required String? name,
  }) async {
    final before = state.value;
    if (before == null || (before.id != null && before.id != id)) return;
    final newRole = role == UserRole.unknown ? before.role : role;
    final newName = name ?? before.name;
    if (newRole == before.role && newName == before.name) return;
    if (newRole != before.role) await _renewToken(before.token);
    // Renewing updates the token in state; signing out clears it.
    final user = state.value;
    if (user == null || user.id != before.id || user.email != before.email) {
      return;
    }
    state = AsyncData(user.withProfile(role: newRole, name: newName));
    try {
      await ref
          .read(tokenStorageProvider)
          .saveProfile(
            role: newRole == UserRole.unknown ? null : newRole.claim,
            name: newName,
          );
    } catch (e) {
      // This session keeps the new values; the next start reloads them.
      debugPrint('Could not save the profile: $e');
    }
  }

  /// Best effort: without a new token the old role's claim stays until the
  /// token expires and the interceptor renews it.
  Future<void> _renewToken(String token) async {
    try {
      await ref
          .read(tokenRefresherProvider)
          .renew(ref.read(dioProvider), token);
    } catch (e) {
      debugPrint('Could not renew the token for the new role: $e');
    }
  }

  /// Signs out; clearing storage can't keep the user signed in. First tells
  /// the backend to stop pushing to this phone, which needs the session, so
  /// it can take up to [DeviceTokenSync.unregisterTimeout]. A second call
  /// meanwhile waits for the first instead of signing out again.
  Future<void> logout() =>
      _loggingOut ??= _logout().whenComplete(() => _loggingOut = null);

  Future<void>? _loggingOut;

  Future<void> _logout() async {
    final pushes = ref.read(deviceTokenSyncProvider);
    await pushes.unregister();
    state = const AsyncData(null);
    ref.read(authTokenProvider.notifier).clear();
    // Also when already signed out, so the next sign-in registers again.
    pushes.signedOut();
    await _clearStorage();
  }

  Future<void> _endSession() async {
    state = const AsyncData(null);
    await _clearStorage();
  }

  static String? _string(Object? value) =>
      value is String && value.isNotEmpty ? value : null;

  /// Best effort: a storage error must never keep the user signed in.
  Future<void> _clearStorage() async {
    try {
      await ref.read(tokenStorageProvider).clear();
    } catch (e) {
      debugPrint('Could not clear the saved session: $e');
    }
  }
}

final authControllerProvider = AsyncNotifierProvider<AuthController, User?>(
  AuthController.new,
);
