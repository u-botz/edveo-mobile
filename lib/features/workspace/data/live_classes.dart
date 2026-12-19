import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'workspace_repository.dart';

class LiveClass {
  const LiveClass({
    required this.id,
    required this.title,
    required this.status,
    this.startsAt,
    this.course = '',
    this.minutes = 60,
    this.provider = '',
    this.roomPath,
  });
  final int id, minutes;
  final String title, status, course, provider;
  final DateTime? startsAt;
  final String? roomPath;
  factory LiveClass.fromJson(Map<String, dynamic> row) {
    final when = row['scheduled_at'] ?? row['date'];
    final date = when is Map ? when['utc'] : when;
    return LiveClass(
      id: jsonInt(row['id']),
      title: jsonText(row['title'], 'Live class'),
      status: jsonText(row['status'], 'pending'),
      startsAt: DateTime.tryParse('$date'),
      course: jsonText(row['course_title']),
      minutes: jsonInt(row['duration_minutes'] ?? row['duration']),
      provider: jsonText(row['provider']),
      roomPath: row['room_path'] as String?,
    );
  }
  bool get ended => {'ended', 'cancelled'}.contains(status);
}

final liveClassesProvider = FutureProvider.autoDispose
    .family<List<LiveClass>, bool>((ref, creator) async {
      final repo = ref.watch(workspaceRepositoryProvider);
      if (creator) {
        // The API scopes this feed to the teacher unless they have view_all.
        final result = await repo.page('/api/tenant/live-sessions');
        return result.rows.map(LiveClass.fromJson).toList();
      }
      final data = await repo.data('/api/mobile/student/live-sessions');
      return [
        for (final key in ['live_now', 'upcoming', 'past'])
          ...jsonRows(data[key]).map(LiveClass.fromJson),
      ];
    });

/// Parse only server-issued join credentials, with no credentials in external URLs.
class LiveJoinTicket {
  const LiveJoinTicket({
    this.url,
    this.server,
    this.token,
    this.waiting = false,
    this.rejected = false,
    this.host,
    this.managers = const [],
    this.canManageBoard = false,
  });
  final String? url, server, token, host;
  final bool waiting, rejected, canManageBoard;
  final List<String> managers;
  factory LiveJoinTicket.fromJson(Map<String, dynamic> value) {
    if (value['provider'] == 'livekit') {
      if (value['join_status'] == 'waiting') {
        return const LiveJoinTicket(waiting: true);
      }
      if (value['join_status'] == 'rejected') {
        return const LiveJoinTicket(rejected: true);
      }
      final server = jsonText(value['server_url']);
      final token = jsonText(value['token']);
      if (!{'wss', 'https'}.contains(Uri.tryParse(server)?.scheme) ||
          token.isEmpty) {
        throw const FormatException(
          'The room could not be opened. Try joining again.',
        );
      }
      return LiveJoinTicket(
        server: server,
        token: token,
        host: value['host_identity'] as String?,
        managers:
            (value['whiteboard_manager_identities'] as List?)
                ?.whereType<String>()
                .toList() ??
            [
              if (value['host_identity'] is String)
                value['host_identity'] as String,
            ],
        canManageBoard: value['can_manage_whiteboard'] == true,
      );
    }
    final url = jsonText(value['join_url'], jsonText(value['join_link']));
    if (!{'https', 'http'}.contains(Uri.tryParse(url)?.scheme)) {
      throw const FormatException('This class has no available join link.');
    }
    return LiveJoinTicket(url: url);
  }
}
