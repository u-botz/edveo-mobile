import 'package:flutter/material.dart';
import '../../../core/widgets/leave_guard.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../auth/presentation/me_providers.dart';
import '../data/workspace_repository.dart';

class ProductEditorScreen extends ConsumerStatefulWidget {
  const ProductEditorScreen({super.key});
  @override
  ConsumerState<ProductEditorScreen> createState() =>
      _ProductEditorScreenState();
}

class _ProductEditorScreenState extends ConsumerState<ProductEditorScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController(),
      _description = TextEditingController(),
      _price = TextEditingController(text: '0'),
      _slug = TextEditingController();
  final _requestKey = newRequestKey();
  bool _saving = false;
  bool _touched = false; // anything typed or switched: Back asks first
  bool _downloadable = false, _community = true;
  String _type = 'course';
  String? _error;
  @override
  void dispose() {
    for (final c in [_title, _description, _price, _slug]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await ref.read(workspaceRepositoryProvider).post(
        '/api/tenant/courses',
        {
          'title': _title.text.trim(),
          'slug': _slug.text.trim(),
          'description': _description.text.trim().isEmpty
              ? null
              : _description.text.trim(),
          'price_amount': parsePriceCents(_price.text),
          'pricing_mode': 'standalone',
          'type': _type,
          'curriculum_mode': 'chapter_lesson',
          'listed_on_website': true,
          'downloadable': _downloadable,
          'forum':
              _community &&
              (ref.read(currentMeProvider)?.hasModule('module.forum') ?? false),
        },
        requestKey: _requestKey,
      );
      final id = jsonInt(jsonMap(result['data'])['id']);
      if (id <= 0) {
        throw const FormatException(
          'The server did not return the new course. Refresh Courses before trying again.',
        );
      }
      ref.invalidate(creatorCoursesProvider);
      if (!mounted) return;
      final title = _title.text.trim();
      final router = GoRouter.of(context);
      Navigator.of(context).pop(true);
      router.push('/standalone/courses/$id/manage', extra: {'title': title});
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = friendlyError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currentMeProvider)?.currency ?? 'INR';
    return LeaveGuard(
      dirty: () => _touched && !_saving,
      message: 'This course has not been created yet. What you typed will be lost.',
      child: Scaffold(
      appBar: AppBar(title: const Text('Create a course')),
      body: SafeArea(
        child: Form(
          key: _form,
          onChanged: () => _touched = true,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Turn what you know into something people can learn.',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: workspaceInk,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Save a draft, add your lessons, then publish when you are ready.',
              ),
              const SizedBox(height: 24),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: workspaceInput('Course format'),
                items: const [
                  DropdownMenuItem(
                    value: 'course',
                    child: Text('Recorded course'),
                  ),
                  DropdownMenuItem(
                    value: 'webinar',
                    child: Text('Live course'),
                  ),
                  DropdownMenuItem(
                    value: 'text',
                    child: Text('Text & resource course'),
                  ),
                ],
                onChanged: _saving ? null : (v) => setState(() => _type = v!),
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: _title,
                enabled: !_saving,
                maxLength: 100,
                decoration: workspaceInput('Course title'),
                validator: (v) => (v?.trim().length ?? 0) < 5
                    ? 'Use at least 5 characters.'
                    : null,
                onChanged: (v) {
                  _slug.text = v
                      .toLowerCase()
                      .replaceAll(RegExp('[^a-z0-9]+'), '-')
                      .replaceAll(RegExp(r'^-+|-+$'), '');
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _slug,
                enabled: !_saving,
                maxLength: 100,
                autocorrect: false,
                decoration: workspaceInput(
                  'Page address',
                  hint: 'my-first-course',
                ),
                validator: (v) =>
                    RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$').hasMatch(v ?? '')
                    ? null
                    : 'Use lowercase letters, numbers, and hyphens.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _description,
                enabled: !_saving,
                minLines: 4,
                maxLines: 8,
                maxLength: 10000,
                decoration: workspaceInput(
                  'Description',
                  helper:
                      'Optional for a draft. Use at least 30 words when adding a description.',
                ),
                validator: (v) =>
                    v != null &&
                        v.trim().isNotEmpty &&
                        v.trim().split(RegExp(r'\s+')).length < 30
                    ? 'Describe your course in at least 30 words.'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('product-price'),
                controller: _price,
                enabled: !_saving,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: workspaceInput(
                  'Price ($currency)',
                  helper: 'Enter 0 for a free course.',
                ),
                validator: (v) => parsePriceCents(v ?? '') == null
                    ? 'Enter a valid amount with up to 2 decimal places.'
                    : null,
              ),
              const SizedBox(height: 12),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _downloadable,
                onChanged: _saving
                    ? null
                    : (v) => setState(() {
                        _downloadable = v;
                        _touched = true;
                      }),
                title: const Text('Allow supported lesson downloads'),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _community,
                onChanged: _saving
                    ? null
                    : (v) => setState(() {
                        _community = v;
                        _touched = true;
                      }),
                title: const Text('Enable course discussions'),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.red),
                  ),
                ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_rounded),
                label: Text(
                  _saving ? 'Saving draft…' : 'Create draft & add lessons',
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    ));
  }
}
