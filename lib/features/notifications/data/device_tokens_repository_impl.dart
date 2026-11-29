import 'package:dio/dio.dart';

import '../../../core/errors/failures.dart';
import '../domain/device_tokens_repository.dart';

/// `POST /device-tokens` and `POST /device-tokens/unregister`.
class DeviceTokensRepositoryImpl implements DeviceTokensRepository {
  const DeviceTokensRepositoryImpl(this._dio);

  final Dio _dio;

  /// The backend's answer when another request stored the same token at the
  /// same moment. Sending it again works.
  static const conflictCode = 'DEVICE_TOKEN_CONFLICT';

  @override
  Future<void> register(String token, String platform) async {
    Future<void> send() => _dio.post<Object?>(
      '/device-tokens',
      data: {'token': token, 'platform': platform},
    );
    try {
      try {
        await send();
      } on DioException catch (e) {
        if (Failure.errorCode(e) != conflictCode) rethrow;
        await send();
      }
    } on DioException catch (e) {
      throw Failure.fromDio(e);
    }
  }

  @override
  Future<void> unregister(String token) async {
    try {
      await _dio.post<Object?>(
        '/device-tokens/unregister',
        data: {'token': token},
      );
    } on DioException catch (e) {
      throw Failure.fromDio(e);
    }
  }
}
