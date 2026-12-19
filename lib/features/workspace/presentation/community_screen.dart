import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../student/courses/data/course_detail_data.dart' show studentDioProvider;
import '../data/workspace_repository.dart';

/// A question or reply as the forum API takes it. A photo of the question can stand in for the
/// text, which the server still requires.
Future<FormData> forumPost({String? title, required String body, String? photoPath}) async =>
    FormData.fromMap({
      'title': ?title,
      'description': body.isEmpty && photoPath != null ? 'See the photo.' : body,
      if (photoPath != null) 'image': await MultipartFile.fromFile(photoPath),
    });

String replyStatus(Object? count) => switch (jsonInt(count)) {
  0 => 'Waiting for a reply',
  1 => '1 reply',
  final n => '$n replies',
};

/// The photo on a question or reply; tap to zoom into the working.
class _Photo extends StatelessWidget {
  const _Photo(this.url);
  final Object? url;

  @override
  Widget build(BuildContext context) {
    final address = jsonText(url);
    if (address.isEmpty) return const SizedBox.shrink();
    final image = Image.network(
      address,
      semanticLabel: 'Attached photo',
      errorBuilder: (_, _, _) => const Text("The photo couldn't be loaded."),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: InkWell(
        onTap: () => showDialog<void>(
          context: context,
          builder: (dialog) => Dialog.fullscreen(
            backgroundColor: Colors.black,
            child: Stack(
              children: [
                Positioned.fill(child: InteractiveViewer(maxScale: 6, child: image)),
                SafeArea(
                  child: IconButton(
                    tooltip: 'Close photo',
                    color: Colors.white,
                    onPressed: () => Navigator.pop(dialog),
                    icon: const Icon(Icons.close),
                  ),
                ),
              ],
            ),
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 280),
          child: image,
        ),
      ),
    );
  }
}

class CommunityScreen extends ConsumerWidget {
  const CommunityScreen({super.key, this.creator = false});
  final bool creator;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = creator ? creatorCoursesProvider : learnerCoursesProvider;
    return Scaffold(
      backgroundColor: workspaceBackground,
      appBar: AppBar(title: const Text('Community')),
      body: WorkspaceState(
        value: ref.watch(provider),
        onRetry: () => ref.invalidate(provider),
        builder: (courses) {
          if (courses.isEmpty) {
            return const WorkspaceEmpty(
              title: 'Learn together',
              message: 'Course discussions appear here when you have a course.',
            );
          }
          return RefreshIndicator(
            onRefresh: () => ref.refresh(provider.future),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 20),
                  child: Text(
                    'Ask questions, share progress, and keep the conversation going.',
                    style: TextStyle(fontSize: 17, height: 1.5),
                  ),
                ),
                for (final course in courses)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: WorkspaceCard(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        contentPadding: const EdgeInsets.all(16),
                        leading: const CircleAvatar(
                          child: Icon(Icons.forum_outlined),
                        ),
                        title: Text(
                          jsonText(course['title'], 'Course'),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: const Text('Discussions & doubts'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => pushWorkspace(
                          context,
                          CourseCommunityScreen(
                            courseId: jsonInt(
                              course['course_id'] ?? course['id'],
                            ),
                            title: jsonText(course['title'], 'Community'),
                          ),
                        ),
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
}

class CourseCommunityScreen extends ConsumerWidget {
  const CourseCommunityScreen({
    super.key,
    required this.courseId,
    required this.title,
  });
  final int courseId;
  final String title;
  Future<void> _ask(BuildContext context, WidgetRef ref) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => _ComposeDiscussion(courseId: courseId)),
    );
    if (saved == true) ref.invalidate(forumTopicsProvider(courseId));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: Text(title)),
    backgroundColor: workspaceBackground,
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _ask(context, ref),
      icon: const Icon(Icons.add_comment_outlined),
      label: const Text('Ask a doubt'),
    ),
    body: WorkspaceState(
      value: ref.watch(forumTopicsProvider(courseId)),
      onRetry: () => ref.invalidate(forumTopicsProvider(courseId)),
      builder: (topics) => RefreshIndicator(
        onRefresh: () => ref.refresh(forumTopicsProvider(courseId).future),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
          children: [
            if (topics.isEmpty)
              const WorkspaceEmpty(
                title: 'Start the conversation',
                message: 'Ask a question or share something you learned.',
              ),
            for (final topic in topics)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: WorkspaceCard(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(18),
                    leading: Icon(
                      topic['isPinned'] == true
                          ? Icons.push_pin_outlined
                          : Icons.chat_bubble_outline,
                    ),
                    title: Text(
                      jsonText(topic['title'], 'Discussion'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          jsonText(topic['description']),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 6),
                        // An older server sends no count.
                        if (topic['answerCount'] != null)
                          Text(
                            replyStatus(topic['answerCount']),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                      ],
                    ),
                    trailing: topic['imageUrl'] == null
                        ? null
                        : const Icon(Icons.image_outlined, semanticLabel: 'Has a photo'),
                    onTap: () async {
                      await Navigator.of(context).push<void>(
                        MaterialPageRoute(builder: (_) => _DiscussionScreen(topic: topic)),
                      );
                      ref.invalidate(forumTopicsProvider(courseId));
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _DiscussionScreen extends ConsumerWidget {
  const _DiscussionScreen({required this.topic});
  final Map<String, dynamic> topic;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = jsonInt(topic['id']);
    return Scaffold(
      appBar: AppBar(title: const Text('Discussion')),
      backgroundColor: workspaceBackground,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final saved = await Navigator.of(context).push<bool>(
            MaterialPageRoute(builder: (_) => _ComposeDiscussion(topicId: id)),
          );
          if (saved == true) ref.invalidate(forumAnswersProvider(id));
        },
        icon: const Icon(Icons.reply_rounded),
        label: const Text('Reply'),
      ),
      body: WorkspaceState(
        value: ref.watch(forumAnswersProvider(id)),
        onRetry: () => ref.invalidate(forumAnswersProvider(id)),
        builder: (answers) => RefreshIndicator(
          onRefresh: () => ref.refresh(forumAnswersProvider(id).future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            children: [
              WorkspaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      jsonText(topic['title']),
                      style: const TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SelectableText(jsonText(topic['description'])),
                    _Photo(topic['imageUrl']),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  'Replies',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              for (final answer in answers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: WorkspaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(jsonText(answer['description'])),
                        _Photo(answer['imageUrl']),
                      ],
                    ),
                  ),
                ),
              if (answers.isEmpty)
                const Text('No replies yet. Be the first to help.'),
            ],
          ),
        ),
      ),
    );
  }
}

class _ComposeDiscussion extends ConsumerStatefulWidget {
  const _ComposeDiscussion({this.courseId, this.topicId});
  final int? courseId, topicId;
  @override
  ConsumerState<_ComposeDiscussion> createState() => _ComposeDiscussionState();
}

class _ComposeDiscussionState extends ConsumerState<_ComposeDiscussion> {
  final _title = TextEditingController(), _body = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _saving = false;
  String? _error;
  String? _photo;

  Future<void> _pick(ImageSource source) async {
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 2000,
        maxHeight: 2000,
        imageQuality: 80,
      );
      if (file != null && mounted) setState(() => _photo = file.path);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Allow camera or photo access in your phone settings.');
      }
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(studentDioProvider).post<Object?>(
        widget.topicId == null
            ? '/api/tenant/communication/courses/${widget.courseId}/forum'
            : '/api/tenant/communication/forum/topics/${widget.topicId}/answers',
        data: await forumPost(
          title: widget.topicId == null ? _title.text.trim() : null,
          body: _body.text.trim(),
          photoPath: _photo,
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.topicId == null ? 'Ask a doubt' : 'Write a reply'),
    ),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (widget.topicId == null) ...[
            TextFormField(
              controller: _title,
              enabled: !_saving,
              maxLength: 255,
              decoration: workspaceInput('What is your doubt about?'),
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'Add a title.' : null,
            ),
            const SizedBox(height: 20),
          ],
          TextFormField(
            controller: _body,
            enabled: !_saving,
            minLines: 6,
            maxLines: 12,
            decoration: workspaceInput('Your message'),
            validator: (v) => _photo == null && (v == null || v.trim().isEmpty)
                ? 'Write your message or add a photo.'
                : null,
          ),
          const SizedBox(height: 12),
          if (_photo == null)
            Wrap(
              spacing: 12,
              children: [
                OutlinedButton.icon(
                  onPressed: _saving ? null : () => _pick(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Take a photo'),
                ),
                OutlinedButton.icon(
                  onPressed: _saving ? null : () => _pick(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('From gallery'),
                ),
              ],
            )
          else ...[
            Image.file(File(_photo!), height: 220, semanticLabel: 'Photo to send'),
            TextButton.icon(
              onPressed: _saving ? null : () => setState(() => _photo = null),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Remove photo'),
            ),
          ],
          const SizedBox(height: 20),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Posting…' : 'Post'),
          ),
        ],
      ),
    ),
  );
}
