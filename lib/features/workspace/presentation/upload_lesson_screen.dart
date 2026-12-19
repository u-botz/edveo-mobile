import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../file_manager/data/repositories/file_manager_repository.dart';
import '../data/lesson_upload.dart';
import '../data/workspace_repository.dart';
import '../../auth/presentation/me_providers.dart';

class UploadLessonScreen extends ConsumerStatefulWidget {
  const UploadLessonScreen({
    super.key,
    required this.courseId,
    required this.chapterId,
  });
  final int courseId, chapterId;
  @override
  ConsumerState<UploadLessonScreen> createState() => _UploadLessonScreenState();
}

class _UploadLessonScreenState extends ConsumerState<UploadLessonScreen> {
  final _title = TextEditingController();
  late final LessonUpload _upload;
  PlatformFile? _file;
  bool _busy = false;
  bool _allowDownload = false;
  double _progress = 0;
  String? _error;
  @override
  void initState() {
    super.initState();
    _upload = LessonUpload(ref.read(workspaceRepositoryProvider));
  }

  @override
  void dispose() {
    _title.dispose();
    _upload.close();
    unawaited(_upload.abort());
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['mp4', 'mov', 'webm', 'm4v', 'pdf'],
        withData: false,
      );
      final selected = result?.files.firstOrNull;
      if (!mounted || selected == null) return;
      if (selected.path == null) {
        throw const FormatException('Choose a file stored on this device.');
      }
      if (selected.extension?.toLowerCase() == 'pdf' &&
          selected.size > 20 * 1024 * 1024) {
        throw const FormatException('PDF files must be 20 MB or smaller.');
      }
      if (selected.size > 4294967296) {
        throw const FormatException('Videos must be 4 GB or smaller.');
      }
      setState(() {
        _file = selected;
        _error = null;
        if (_title.text.isEmpty) {
          _title.text = selected.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
        }
      });
    } catch (e) {
      if (mounted) showWorkspaceError(context, e);
    }
  }

  Future<void> _save() async {
    if (_busy || _file == null) return;
    if (_title.text.trim().length < 3) {
      setState(
        () => _error = 'Use at least 3 characters for your lesson title.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _progress = 0;
    });
    try {
      final file = File(_file!.path!);
      final pdf = _file!.extension?.toLowerCase() == 'pdf';
      void progress(double p) {
        if (mounted) setState(() => _progress = p);
      }

      final int fileId;
      if (pdf) {
        final uploaded = await ref
            .read(fileManagerRepositoryProvider)
            .uploadFile(
              file: file,
              mimeType: 'application/pdf',
              onProgress: progress,
              cancelToken: _upload.cancel,
            );
        fileId = uploaded.id;
      } else {
        final mime = switch (_file!.extension?.toLowerCase()) {
          'mov' => 'video/quicktime',
          'webm' => 'video/webm',
          _ => 'video/mp4',
        };
        fileId = await _upload.video(file, mime, progress);
      }
      await ref.read(workspaceRepositoryProvider).post(
        '/api/tenant/courses/${widget.courseId}/chapters/${widget.chapterId}/files',
        {
          'title': _title.text.trim(),
          'file_source': 'upload',
          'file_path': 'mf:$fileId',
          'file_type': pdf ? 'pdf' : 'video',
          'accessibility': 'paid',
          'volume_mb': _file!.size / 1048576,
          'downloadable': pdf || _allowDownload,
          'status': 'active',
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              pdf
                  ? 'PDF added to your course.'
                  : 'Video uploaded. It will be playable after processing.',
            ),
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = friendlyError(e);
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Upload a lesson')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Bring your content to life.',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          const Text(
            'Upload a video or PDF directly from your phone. Keep this page open while it uploads.',
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: _busy ? null : _pick,
            icon: const Icon(Icons.upload_file_outlined),
            label: Text(_file?.name ?? 'Choose video or PDF'),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _title,
            enabled: !_busy,
            maxLength: 255,
            decoration: workspaceInput('Lesson title'),
          ),
          if (_file != null &&
              _file!.extension?.toLowerCase() != 'pdf' &&
              ref
                      .watch(currentMeProvider)
                      ?.hasCapability('course.access.manage') ==
                  true)
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Allow offline downloads'),
              value: _allowDownload,
              onChanged: _busy
                  ? null
                  : (v) => setState(() => _allowDownload = v),
            ),
          if (_busy) ...[
            const SizedBox(height: 20),
            LinearProgressIndicator(value: _progress),
            const SizedBox(height: 8),
            Text('${(_progress * 100).round()}% uploaded'),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
          if (_busy)
            TextButton(
              onPressed: () => _upload.cancel.cancel('Cancelled by creator'),
              child: const Text('Cancel upload'),
            ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy || _file == null ? null : _save,
            child: Text(_busy ? 'Uploading…' : 'Upload & add to course'),
          ),
        ],
      ),
    ),
  );
}
