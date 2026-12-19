import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/links.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../data/workspace_repository.dart';
import 'records_screen.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});
  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  int _revision = 0;
  bool _busy = false;
  Future<void> _read(Map<String, dynamic>? row) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(workspaceRepositoryProvider)
          .post(
            row == null
                ? '/api/mobile/notifications/read-all'
                : '/api/mobile/notifications/${jsonInt(row['id'])}/read',
            {},
          );
      if (mounted) setState(() => _revision++);
      // Notification links are server-owned paths; keep the tenant's hostname fixed.
      final path = row?['action_url'];
      if (path is String &&
          path.startsWith('/') &&
          !path.startsWith('//') &&
          mounted) {
        await openTenantWeb(context, path);
      }
    } catch (e) {
      if (mounted) showWorkspaceError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => RecordsScreen(
    key: ValueKey(_revision),
    title: 'Notifications',
    path: '/api/mobile/notifications',
    emptyMessage:
        'Class reminders, announcements, and replies will appear here.',
    actions: [
      TextButton(
        onPressed: _busy ? null : () => _read(null),
        child: const Text('Read all'),
      ),
    ],
    itemBuilder: (context, row) => WorkspaceCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        contentPadding: const EdgeInsets.all(16),
        leading: Icon(
          row['is_read'] == true
              ? Icons.notifications_none
              : Icons.notifications_active_outlined,
          color: workspaceBlue,
        ),
        title: Text(
          jsonText(row['title'], 'Notification'),
          style: TextStyle(
            fontWeight: row['is_read'] == true
                ? FontWeight.w500
                : FontWeight.w800,
          ),
        ),
        subtitle: Text(jsonText(row['body'])),
        onTap: _busy ? null : () => _read(row),
      ),
    ),
  );
}
