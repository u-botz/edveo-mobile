import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:dio/dio.dart';
import 'workspace_repository.dart';

/// Same two upload lanes as the web editor. The API chooses the lane. Video bytes go to the
/// media provider through a separate Dio instance, which never has the user's bearer token.
class LessonUpload {
  LessonUpload(this.api, {Dio? media})
    : media =
          media ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 60),
              sendTimeout: const Duration(minutes: 5),
            ),
          );
  final WorkspaceRepository api;
  final Dio media;
  final cancel = CancelToken();
  int? _slot;
  bool _completed = false;
  void close() {
    cancel.cancel('Upload closed');
    media.close(force: true);
  }

  static Uri secureUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const FormatException(
        'The upload server returned an invalid destination.',
      );
    }
    return uri;
  }

  Future<int> video(
    File file,
    String mime,
    void Function(double) progress,
  ) async {
    _completed = false;
    _slot = null;
    try {
      final size = await file.length();
      final result = await api
          .post('/api/tenant/file-manager/videos/initiate', {
            'filename': file.uri.pathSegments.last,
            'file_size': size,
            'mime_type': mime,
          });
      final data = jsonMap(result['data']);
      final id = _slot = jsonInt(data['file_id']);
      if (id <= 0) throw const FormatException('No video upload was created.');
      if (data['lane'] == 'r2') {
        final partSize = jsonInt(jsonMap(data['multipart'])['part_size_bytes']);
        if (partSize < 5242880) {
          throw const FormatException('Invalid video part size.');
        }
        final count = (size / partSize).ceil();
        final completed = <Map<String, dynamic>>[];
        for (var part = 1; part <= count; part++) {
          if (cancel.isCancelled) {
            throw DioException.requestCancelled(
              requestOptions: RequestOptions(),
              reason: 'Cancelled',
            );
          }
          final signed = jsonMap(
            (await api.post('/api/tenant/file-manager/videos/$id/parts/sign', {
              'part_numbers': [part],
            }))['data'],
          );
          final row = jsonRows(
            signed['parts'],
          ).where((p) => jsonInt(p['part_number']) == part).firstOrNull;
          if (row == null) {
            throw const FormatException('Could not sign this upload part.');
          }
          final start = (part - 1) * partSize, end = min(size, part * partSize);
          Response<dynamic>? uploaded;
          for (var attempt = 0; attempt < 3; attempt++) {
            try {
              uploaded = await media.putUri(
                secureUrl(jsonText(row['url'])),
                data: file.openRead(start, end),
                options: Options(
                  headers: {Headers.contentLengthHeader: end - start},
                  contentType: 'application/octet-stream',
                ),
                cancelToken: cancel,
                onSendProgress: (sent, _) => progress((start + sent) / size),
              );
              break;
            } on DioException {
              if (cancel.isCancelled || attempt == 2) rethrow;
            }
          }
          final etag = uploaded?.headers.value('etag');
          if (etag == null || etag.isEmpty) {
            throw const FormatException(
              'The upload server did not confirm the video part.',
            );
          }
          completed.add({'part_number': part, 'etag': etag});
        }
        await api.post('/api/tenant/file-manager/videos/$id/complete', {
          'parts': completed,
        });
      } else if (data['lane'] == 'bunny') {
        final tus = jsonMap(data['tus']);
        final headers = <String, dynamic>{
          'Tus-Resumable': '1.0.0',
          'AuthorizationSignature': tus['authorization_signature'],
          'AuthorizationExpire': '${tus['authorization_expire']}',
          'VideoId': tus['video_id'],
          'LibraryId': tus['library_id'],
        };
        final endpoint = Uri.https('video.bunnycdn.com', '/tusupload');
        final created = await media.postUri(
          endpoint,
          options: Options(
            headers: {
              ...headers,
              'Upload-Length': size,
              'Upload-Metadata':
                  'filetype ${base64Encode(utf8.encode(mime))},title ${base64Encode(utf8.encode(file.uri.pathSegments.last))}',
            },
          ),
          cancelToken: cancel,
        );
        final location = created.headers.value('location');
        if (location == null) {
          throw const FormatException(
            'The video provider did not create an upload.',
          );
        }
        final uploadUrl = secureUrl(endpoint.resolve(location).toString());
        if (uploadUrl.host != endpoint.host) {
          throw const FormatException(
            'The video provider returned an unexpected upload host.',
          );
        }
        var offset = 0;
        while (offset < size) {
          final end = min(size, offset + 8 * 1024 * 1024);
          await media.patchUri(
            uploadUrl,
            data: file.openRead(offset, end),
            options: Options(
              headers: {
                ...headers,
                'Upload-Offset': offset,
                Headers.contentLengthHeader: end - offset,
              },
              contentType: 'application/offset+octet-stream',
            ),
            cancelToken: cancel,
            onSendProgress: (sent, _) => progress((offset + sent) / size),
          );
          offset = end;
        }
        await api.post('/api/tenant/file-manager/videos/$id/complete', {});
      } else {
        throw const FormatException(
          'This video upload method is not supported.',
        );
      }
      _completed = true;
      return id;
    } catch (_) {
      await abort();
      rethrow;
    }
  }

  Future<void> abort() async {
    if (_slot != null && !_completed) {
      final id = _slot;
      _slot = null;
      try {
        await api.post('/api/tenant/file-manager/videos/$id/abort', {});
      } catch (_) {
        /* Server cleanup expires interrupted uploads as a fallback. */
      }
    }
  }
}
