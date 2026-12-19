import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/links.dart';
import '../../../core/widgets/course_cover.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../student/purchase/course_purchase.dart';
import '../data/workspace_repository.dart';

class _BuyButton extends ConsumerStatefulWidget {
  const _BuyButton({required this.item});
  final Map<String, dynamic> item;
  @override
  ConsumerState<_BuyButton> createState() => _BuyButtonState();
}

class _BuyButtonState extends ConsumerState<_BuyButton> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final free = widget.item['is_free'] == true;
    return FilledButton(
      onPressed: _busy
          ? null
          : () async {
              setState(() => _busy = true);
              await buyCourse(
                context,
                ref,
                courseId: jsonInt(widget.item['id']),
                title: jsonText(widget.item['title'], 'Course'),
                isFree: free,
              );
              if (mounted) setState(() => _busy = false);
            },
      child: _busy
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(free ? 'Join for free' : 'Buy course'),
    );
  }
}

class DiscoveryScreen extends ConsumerWidget {
  const DiscoveryScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    backgroundColor: workspaceBackground,
    appBar: AppBar(title: const Text('Explore your academy')),
    body: WorkspaceState(
      value: ref.watch(discoveryProvider),
      onRetry: () => ref.invalidate(discoveryProvider),
      builder: (data) {
        final items = [
          ...jsonRows(data['available_programmes']),
          ...jsonRows(data['available_courses']),
        ];
        return RefreshIndicator(
          onRefresh: () => ref.refresh(discoveryProvider.future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Learn something new',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                  color: workspaceInk,
                ),
              ),
              const SizedBox(height: 12),
              const Text('Explore courses and programmes from your educator.'),
              const SizedBox(height: 24),
              if (items.isEmpty)
                const WorkspaceEmpty(
                  title: 'You’re all caught up',
                  message:
                      'New courses and programmes will appear here when your educator publishes them.',
                ),
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: WorkspaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: CourseCover(
                            url: jsonText(item['thumbnail_url']),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          jsonText(item['title'], 'Course'),
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (jsonText(item['summary']).isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            jsonText(item['summary']),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                        const SizedBox(height: 12),
                        Text(
                          jsonText(
                            item['price_formatted'],
                            'See course details',
                          ),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: workspaceBlue,
                          ),
                        ),
                        const SizedBox(height: 16),
                        // A course: bought right here. Programmes still apply on the website.
                        if (item.containsKey('is_free') &&
                            jsonInt(item['id']) > 0)
                          _BuyButton(item: item)
                        else if (item['detail_path'] is String ||
                            item['join_path'] is String ||
                            item['apply_path'] is String)
                          FilledButton(
                            onPressed: () => openTenantWeb(
                              context,
                              jsonText(
                                item['detail_path'],
                                jsonText(
                                  item['join_path'],
                                  jsonText(item['apply_path']),
                                ),
                              ),
                            ),
                            child: const Text('View course'),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}
