import 'package:dio/dio.dart';

import '../../../../core/constants/api_constants.dart';
import '../../../../core/errors/failures.dart';
import '../../domain/entities/profile.dart';
import '../../domain/repositories/profile_repository.dart';
import '../models/profile_model.dart';

class ProfileRepositoryImpl implements ProfileRepository {
  const ProfileRepositoryImpl(this._dio);

  final Dio _dio;

  @override
  Future<Profile> me() async {
    try {
      final res = await _dio.get<Object?>(ApiConstants.mePath);
      return parseProfile(res.data);
    } on DioException catch (e) {
      throw Failure.fromDio(e);
    } on FormatException {
      throw const Failure('Unexpected response from the server.');
    }
  }
}
