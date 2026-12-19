import 'dart:io';

import 'package:dio/dio.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:edveo/features/teacher_standalone/more/quizzes/editor/quiz_editor_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

const _muted = Color(0xFF6B7280);
const _line = Color(0xFFE5E7EB);

/// The server's limit (QuizQuestionImageController).
const maxPictureBytes = 10 * 1024 * 1024;

/// A picture for a question, option or pair side: "Picture" to take or choose one (uploaded at
/// once, as on the website), or the picture with a button to remove it.
class PictureSlot extends ConsumerStatefulWidget {
  const PictureSlot({super.key, required this.quizId, required this.url, required this.onChanged, this.label = 'Picture'});

  final int quizId;
  final String? url;
  final ValueChanged<String?> onChanged;
  final String label;

  @override
  ConsumerState<PictureSlot> createState() => _PictureSlotState();
}

class _PictureSlotState extends ConsumerState<PictureSlot> {
  bool _uploading = false;

  Future<void> _pick() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Take a photo'),
            onTap: () => Navigator.pop(c, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose from gallery'),
            onTap: () => Navigator.pop(c, ImageSource.gallery),
          ),
        ]),
      ),
    );
    if (source == null) return;
    // Re-encoded as JPEG at this size, so the server's types always fit.
    final file = await ImagePicker().pickImage(source: source, maxWidth: 2000, maxHeight: 2000, imageQuality: 85);
    if (file == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (await File(file.path).length() > maxPictureBytes) {
      messenger.showSnackBar(const SnackBar(content: Text('That image is over 10 MB. Use a smaller one.')));
      return;
    }
    setState(() => _uploading = true);
    try {
      final url = await ref.read(quizEditorApiProvider).uploadImage(widget.quizId, file.path, file.name);
      if (mounted) widget.onChanged(url);
    } on DioException catch (e) {
      messenger.showSnackBar(SnackBar(
        content: Text(e.response == null ? "Couldn't upload — no internet." : apiMessage(e)),
      ));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.url;
    if (url == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: _muted, visualDensity: VisualDensity.compact),
          onPressed: _uploading ? null : _pick,
          icon: _uploading
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.add_photo_alternate_outlined, size: 18),
          label: Text(_uploading ? 'Uploading…' : widget.label),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Container(
            decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(8)),
            constraints: const BoxConstraints(maxWidth: 200, maxHeight: 120),
            child: Image.network(
              url,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Padding(
                padding: EdgeInsets.all(12),
                child: Icon(Icons.broken_image_outlined, color: _muted),
              ),
            ),
          ),
        ),
        Column(children: [
          IconButton(
            tooltip: 'Change picture',
            onPressed: _uploading ? null : _pick,
            icon: _uploading
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.swap_horiz_rounded, size: 20),
          ),
          IconButton(
            tooltip: 'Remove picture',
            onPressed: _uploading ? null : () => widget.onChanged(null),
            icon: const Icon(Icons.delete_outline_rounded, size: 20),
          ),
        ]),
      ]),
    );
  }
}
