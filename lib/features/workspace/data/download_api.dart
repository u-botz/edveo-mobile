import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../auth/data/auth_repository.dart';
import 'workspace_repository.dart';

class ApiError implements Exception {
  const ApiError(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
}

/// Adapter for the existing offline lesson engine. Media requests use their own unauthenticated
/// Dio; only API requests receive this app's bearer token and tenant header.
class Api {
  Api(this.dio);
  final Dio dio;
  String _path(String path) => path.startsWith('/api/') ? path : '/api$path';
  Future<Object?> get(String path) async {
    try {
      final body = (await dio.get<Object?>(_path(path))).data;
      final map = jsonMap(body);
      return map.containsKey('data') ? map['data'] : body;
    } on DioException catch (e) {
      throw ApiError(friendlyError(e), statusCode: e.response?.statusCode);
    }
  }

  Future<Object?> post(String path, {Map<String, Object?>? body}) async {
    try {
      final result = (await dio.post<Object?>(_path(path), data: body)).data;
      final map = jsonMap(result);
      return map.containsKey('data') ? map['data'] : result;
    } on DioException catch (e) {
      throw ApiError(friendlyError(e), statusCode: e.response?.statusCode);
    }
  }
}

final downloadApiProvider = Provider<Api>(
  (ref) => Api(ref.watch(apiClientProvider).dio),
);
