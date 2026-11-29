import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/api_constants.dart';
import '../storage/token_storage.dart';
import 'token_provider.dart';

const skipAuthKey = 'skipAuth';
const retriedKey = 'authRetried';

/// Shared by the Dio interceptor, which renews on a 401, and the auth
/// controller, which renews when `/auth/me` reports a new role.
final tokenRefresherProvider = Provider<TokenRefresher>(TokenRefresher.new);

class TokenRefresher {
  TokenRefresher(this._ref);

  final Ref _ref;
  Future<String?>? _running;

  /// The last expired token and the token it was renewed to.
  (String, String)? _renewed;

  /// The current token, when it was renewed from [sent]. A request sent with
  /// an older token is retried only then: after a sign-out and sign-in, the
  /// current token belongs to someone else.
  String? renewedFrom(String? sent) {
    final current = _ref.read(authTokenProvider);
    return _renewed == (sent, current) ? current : null;
  }

  /// Swaps [expired] (or any token the backend should reissue, e.g. after a
  /// role change) for a new one. Null when the refresh token was refused or
  /// the session changed meanwhile; throws [DioException] when offline.
  /// [dio] is the app's client (`dioProvider`), passed in because its
  /// interceptor uses this refresher.
  Future<String?> renew(Dio dio, String expired) =>
      _running ??= _renew(dio, expired).whenComplete(() => _running = null);

  Future<String?> _renew(Dio dio, String expired) async {
    final storage = _ref.read(tokenStorageProvider);
    final refreshToken = await storage.readRefreshToken();
    if (refreshToken == null) return null;

    final Response<Object?> res;
    try {
      res = await dio.post<Object?>(
        ApiConstants.refreshPath,
        data: {'refreshToken': refreshToken},
        options: Options(extra: {skipAuthKey: true}),
      );
    } on DioException catch (e) {
      if (_rejected(e.response?.statusCode)) return null;
      rethrow;
    }

    final tokens = _tokens(res.data);
    if (tokens == null) return null;
    // Signed out, or someone else signed in, during the refresh.
    if (_ref.read(authTokenProvider) != expired) return null;
    await storage.saveTokens(
      token: tokens.$1,
      refreshToken: tokens.$2 ?? refreshToken,
    );
    // The user may have signed out while the tokens were being saved. Signing
    // out clears storage first, so remove what was just written, and don't
    // bring the token back.
    final current = _ref.read(authTokenProvider);
    if (current != expired) {
      if (current == null) await storage.clear();
      return null;
    }
    _renewed = (expired, tokens.$1);
    _ref.read(authTokenProvider.notifier).set(tokens.$1);
    return tokens.$1;
  }

  static bool _rejected(int? status) =>
      status == 400 || status == 401 || status == 403;

  /// The new access token, and the new refresh token when the backend
  /// rotated it. Without one, the stored refresh token stays in use.
  static (String, String?)? _tokens(Object? body) {
    if (body is! Map) return null;
    final data = body['data'] is Map ? body['data'] as Map : body;
    final access = data['accessToken'] ?? data['token'];
    final refresh = data['refreshToken'];
    if (access is! String || access.isEmpty) return null;
    return (access, refresh is String && refresh.isNotEmpty ? refresh : null);
  }
}
