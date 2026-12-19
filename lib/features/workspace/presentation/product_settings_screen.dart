import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/links.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../auth/presentation/me_providers.dart';
import '../data/workspace_repository.dart';

final productSettingsProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, int>(
      (ref, id) => ref
          .watch(workspaceRepositoryProvider)
          .data('/api/tenant/courses/$id'),
    );

/// The canonical API expects a full form. Preserve fields the mobile editor does not expose,
/// and send the server's revision so a concurrent web edit cannot be silently overwritten.
Map<String, dynamic> courseUpdatePayload(
  Map<String, dynamic> course, {
  required String title,
  required String description,
  required int priceCents,
}) {
  final revision = jsonText(course['edit_revision']);
  if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(revision)) {
    throw const FormatException(
      'Refresh this course before editing it. The server did not provide an edit revision.',
    );
  }
  const keys = [
    'title',
    'description',
    'seo_description',
    'teacher_id',
    'category_id',
    'price_amount',
    'pricing_mode',
    'organization_price_amount',
    'capacity',
    'access_days',
    'watermark_enabled',
    'watermark_fields',
    'is_private',
    'listed_on_website',
    'exam_id',
    'subject_id',
    'thumbnail_path',
    'cover_image_path',
    'video_demo_source',
    'video_demo_path',
    'type',
    'course_template',
    'sequential_chapters_enabled',
    'default_installment_plan_id',
    'points',
    'sales_count',
    'duration',
    'support',
    'certificate',
    'downloadable',
    'partner_instructor',
    'forum',
    'subscribe',
    'badges',
    'prerequisites',
    'related_courses',
    'faqs',
    'learning_materials',
    'learning_outcomes',
  ];
  final hierarchy = jsonMap(course['exam_hierarchy']);
  return {
    for (final key in keys)
      if (course.containsKey(key)) key: course[key],
    if (course.containsKey('chapter_id') || hierarchy.containsKey('chapter_id'))
      'chapter_id': course['chapter_id'] ?? hierarchy['chapter_id'],
    if (course.containsKey('topic_id') || hierarchy.containsKey('topic_id'))
      'topic_id': course['topic_id'] ?? hierarchy['topic_id'],
    'title': title,
    'description': description.isEmpty ? null : description,
    'price_amount': priceCents,
    'expected_edit_revision': revision,
  };
}

class ProductSettingsScreen extends ConsumerStatefulWidget {
  const ProductSettingsScreen({super.key, required this.courseId});
  final int courseId;
  @override
  ConsumerState<ProductSettingsScreen> createState() =>
      _ProductSettingsScreenState();
}

class _ProductSettingsScreenState extends ConsumerState<ProductSettingsScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController(),
      _description = TextEditingController(),
      _price = TextEditingController();
  Map<String, dynamic>? _original;
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final body = courseUpdatePayload(
        _original!,
        title: _title.text.trim(),
        description: _description.text.trim(),
        priceCents: parsePriceCents(_price.text)!,
      );
      await ref
          .read(workspaceRepositoryProvider)
          .dio
          .put('/api/tenant/courses/${widget.courseId}', data: body);
      ref.invalidate(productSettingsProvider(widget.courseId));
      ref.invalidate(creatorCoursesProvider);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = friendlyError(e);
          _busy = false;
        });
      }
    }
  }

  Future<void> _publish(bool value) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          value ? 'Publish this course?' : 'Unpublish this course?',
        ),
        content: Text(
          value
              ? 'Your course will become available according to its visibility settings.'
              : 'New students will no longer be able to buy this course.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(value ? 'Publish' : 'Unpublish'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(workspaceRepositoryProvider)
          .publish(widget.courseId, value);
      ref.invalidate(productSettingsProvider(widget.courseId));
      ref.invalidate(creatorCoursesProvider);
      _original = null;
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentMeProvider);
    final canEdit = me?.hasCapability('course.edit') == true;
    return Scaffold(
      appBar: AppBar(title: const Text('Course settings')),
      body: WorkspaceState(
        value: ref.watch(productSettingsProvider(widget.courseId)),
        onRetry: () => ref.invalidate(productSettingsProvider(widget.courseId)),
        builder: (data) {
          if (_original == null) {
            _original = data;
            _title.text = jsonText(data['title']);
            _description.text = jsonText(data['description']);
            final cents = jsonInt(data['price_amount']);
            _price.text =
                '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';
          }
          final published = {'published', 'active'}.contains(data['status']);
          return Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  published ? 'Published' : jsonText(data['status'], 'Draft'),
                  style: const TextStyle(
                    color: workspaceBlue,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _title,
                  enabled: canEdit && !_busy,
                  maxLength: 100,
                  decoration: workspaceInput('Course title'),
                  validator: (v) => (v?.trim().length ?? 0) < 5
                      ? 'Use at least 5 characters.'
                      : null,
                ),
                const SizedBox(height: 18),
                TextFormField(
                  controller: _description,
                  enabled: canEdit && !_busy,
                  minLines: 4,
                  maxLines: 10,
                  decoration: workspaceInput('Description'),
                  validator: (v) =>
                      v != null &&
                          v.trim().isNotEmpty &&
                          v.trim().split(RegExp(r'\s+')).length < 30
                      ? 'Use at least 30 words.'
                      : null,
                ),
                const SizedBox(height: 18),
                TextFormField(
                  controller: _price,
                  enabled: canEdit && !_busy && data['pricing_mode'] != 'batch',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: workspaceInput(
                    'Price (${me?.currency ?? 'INR'})',
                    helper: data['pricing_mode'] == 'batch'
                        ? 'This course follows its batch pricing.'
                        : null,
                  ),
                  validator: (v) => parsePriceCents(v ?? '') == null
                      ? 'Enter a valid price.'
                      : null,
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                const SizedBox(height: 24),
                if (canEdit)
                  FilledButton(
                    onPressed: _busy ? null : _save,
                    child: Text(_busy ? 'Saving…' : 'Save changes'),
                  ),
                const SizedBox(height: 16),
                if (me?.hasCapability('course.publish') == true &&
                    data['status'] != 'archived')
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _publish(!published),
                    icon: Icon(
                      published
                          ? Icons.unpublished_outlined
                          : Icons.publish_outlined,
                    ),
                    label: Text(
                      published ? 'Unpublish course' : 'Publish course',
                    ),
                  ),
                if (published)
                  TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () async {
                            final url = await tenantWebUrl(
                              '/courses/${jsonText(data['slug'])}',
                            );
                            if (url != null && context.mounted) {
                              await copyLink(context, url);
                            }
                          },
                    icon: const Icon(Icons.link),
                    label: const Text('Copy course sales link'),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
