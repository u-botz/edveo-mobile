import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/data/auth_repository.dart';

Map<String, dynamic> jsonMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};
List<Map<String, dynamic>> jsonRows(Object? value) => value is List
    ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : [];
int jsonInt(Object? value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;
String jsonText(Object? value, [String fallback = '']) =>
    value is String && value.isNotEmpty ? value : fallback;
String newRequestKey() => List.generate(
  24,
  (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();

/// Integer minor units only: never round prices through a binary floating point value.
int? parsePriceCents(String input) {
  final value = input.trim();
  if (!RegExp(r'^\d{1,9}(?:\.\d{1,2})?$').hasMatch(value)) return null;
  final parts = value.split('.');
  return int.parse(parts[0]) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts[1].padRight(2, '0')));
}

class WorkspacePage {
  const WorkspacePage(
    this.rows, {
    this.page = 1,
    this.lastPage = 1,
    this.total = 0,
  });
  final List<Map<String, dynamic>> rows;
  final int page, lastPage, total;
  factory WorkspacePage.fromJson(Object? response) {
    final root = jsonMap(response);
    final nested = jsonMap(root['data']);
    final meta = jsonMap(root['meta'] ?? nested);
    return WorkspacePage(
      jsonRows(root['data'] is List ? root['data'] : nested['data']),
      page: max(1, jsonInt(meta['current_page'])),
      lastPage: max(1, jsonInt(meta['last_page'])),
      total: jsonInt(meta['total']),
    );
  }
}

class WorkspaceRepository {
  WorkspaceRepository(this.dio);
  final Dio dio;
  Future<Object?> get(String path, {Map<String, dynamic>? query}) async =>
      (await dio.get<Object?>(path, queryParameters: query)).data;
  Future<Map<String, dynamic>> data(
    String path, {
    Map<String, dynamic>? query,
  }) async => jsonMap(jsonMap(await get(path, query: query))['data']);
  Future<List<Map<String, dynamic>>> rows(String path) async =>
      jsonRows(jsonMap(await get(path))['data']);
  Future<WorkspacePage> page(
    String path, {
    int page = 1,
    String? search,
  }) async => WorkspacePage.fromJson(
    await get(
      path,
      query: {
        'page': page,
        'per_page': 20,
        if (search != null && search.isNotEmpty) 'search': search,
      },
    ),
  );
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    String? requestKey,
  }) async => jsonMap(
    (await dio.post<Object?>(
      path,
      data: body,
      options: requestKey == null
          ? null
          : Options(headers: {'Idempotency-Key': requestKey}),
    )).data,
  );
  Future<void> publish(int courseId, bool published) async {
    await dio.patch<Object?>(
      '/api/tenant/courses/$courseId/status',
      data: {'status': published ? 'published' : 'draft'},
    );
  }
}

final workspaceRepositoryProvider = Provider<WorkspaceRepository>(
  (ref) => WorkspaceRepository(ref.watch(apiClientProvider).dio),
);
final discoveryProvider = FutureProvider.autoDispose(
  (ref) => ref
      .watch(workspaceRepositoryProvider)
      .data('/api/mobile/student/discovery'),
);
final notificationsProvider = FutureProvider.autoDispose(
  (ref) =>
      ref.watch(workspaceRepositoryProvider).page('/api/mobile/notifications'),
);
final creatorCoursesProvider = FutureProvider.autoDispose((ref) async {
  final data = await ref
      .watch(workspaceRepositoryProvider)
      .data('/api/mobile/standalone-teacher/courses');
  return jsonRows(data['courses']);
});
final learnerCoursesProvider = FutureProvider.autoDispose(
  (ref) => ref
      .watch(workspaceRepositoryProvider)
      .rows('/api/mobile/student/courses'),
);
final forumTopicsProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, int>(
      (ref, id) => ref
          .watch(workspaceRepositoryProvider)
          .rows('/api/tenant/communication/courses/$id/forum'),
    );
final forumAnswersProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, int>(
      (ref, id) => ref
          .watch(workspaceRepositoryProvider)
          .rows('/api/tenant/communication/forum/topics/$id/answers'),
    );
