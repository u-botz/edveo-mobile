import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../auth/presentation/me_providers.dart';
import '../data/workspace_repository.dart';

class ScheduleClassScreen extends ConsumerStatefulWidget {
  const ScheduleClassScreen({super.key});
  @override
  ConsumerState<ScheduleClassScreen> createState() =>
      _ScheduleClassScreenState();
}

class _ScheduleClassScreenState extends ConsumerState<ScheduleClassScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController(),
      _link = TextEditingController(),
      _duration = TextEditingController(text: '60');
  final _key = newRequestKey();
  DateTime _date = DateTime.now().add(const Duration(hours: 1));
  int? _courseId;
  String _provider = 'local';
  bool _notify = false;
  @override
  void initState() {
    super.initState();
    final me = ref.read(currentMeProvider);
    if (me?.hasCapability('live_session.group.host') == true &&
        me?.hasModule('feature.live.webinar') == true) {
      _provider = 'edveo';
    }
  }

  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    for (final c in [_title, _link, _duration]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 730)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_date),
    );
    if (time != null && mounted) {
      setState(
        () => _date = DateTime(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        ),
      );
    }
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    if (_provider != 'edveo' && !_date.isAfter(DateTime.now())) {
      setState(() => _error = 'Choose a future start time.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await ref.read(workspaceRepositoryProvider).post(
        _provider == 'edveo'
            ? '/api/tenant/live-sessions/group'
            : '/api/tenant/live-sessions',
        {
          if (_provider == 'edveo') ...{
            'kind': 'webinar',
            'audience_scope': 'course',
            'session_date': DateFormat('yyyy-MM-dd').format(_date),
            'start_time': DateFormat('HH:mm').format(_date),
          },
          'title': _title.text.trim(),
          'course_id': _courseId,
          'date': DateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'").format(_date.toUtc()),
          'duration': int.parse(_duration.text),
          if (_provider != 'edveo') 'provider': _provider,
          if (_link.text.trim().isNotEmpty) 'join_link': _link.text.trim(),
          'idempotency_key': _key,
        },
      );
      final id = jsonInt(jsonMap(result['data'])['id']);
      if (_notify && id > 0) {
        try {
          await ref
              .read(workspaceRepositoryProvider)
              .post('/api/tenant/live-sessions/$id/notify', {});
        } catch (e) {
          if (mounted) showWorkspaceError(context, e);
        }
      }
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
  Widget build(BuildContext context) {
    final me = ref.watch(currentMeProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Schedule a class')),
      body: WorkspaceState(
        value: ref.watch(creatorCoursesProvider),
        onRetry: () => ref.invalidate(creatorCoursesProvider),
        builder: (courses) => Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              TextFormField(
                controller: _title,
                enabled: !_saving,
                maxLength: 255,
                decoration: workspaceInput('Class title'),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Enter a class title.'
                    : null,
              ),
              const SizedBox(height: 18),
              DropdownButtonFormField<int>(
                initialValue: _courseId,
                isExpanded: true,
                decoration: workspaceInput('Course'),
                items: [
                  for (final c in courses)
                    DropdownMenuItem(
                      value: jsonInt(c['id']),
                      child: Text(
                        jsonText(c['title']),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _courseId = v),
                validator: (v) =>
                    v == null ? 'Choose a course for your class.' : null,
              ),
              const SizedBox(height: 18),
              OutlinedButton.icon(
                onPressed: _saving ? null : _pickDate,
                icon: const Icon(Icons.event_outlined),
                label: Text(DateFormat('EEE, d MMM · h:mm a').format(_date)),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 18),
                child: Text(
                  _provider == 'edveo'
                      ? 'Academy timezone: ${me?.timezone ?? 'UTC'}. Choose the time in this timezone.'
                      : 'Time is shown in your device’s local timezone.',
                ),
              ),
              TextFormField(
                controller: _duration,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                decoration: workspaceInput('Duration in minutes'),
                validator: (v) {
                  final n = int.tryParse(v ?? '');
                  return n == null || n < 5 || n > 600
                      ? 'Use 5–600 minutes.'
                      : null;
                },
              ),
              const SizedBox(height: 18),
              DropdownButtonFormField<String>(
                initialValue: _provider,
                decoration: workspaceInput('Class provider'),
                items: [
                  if (me?.hasCapability('live_session.group.host') == true &&
                      me?.hasModule('feature.live.webinar') == true)
                    const DropdownMenuItem(
                      value: 'edveo',
                      child: Text('Edveo Live webinar'),
                    ),
                  if (me?.hasCapability('live_session.manage') == true)
                    const DropdownMenuItem(
                      value: 'local',
                      child: Text('Meeting link'),
                    ),
                  if (me?.hasModule('feature.live.zoom') == true)
                    const DropdownMenuItem(
                      value: 'zoom',
                      child: Text('Connected Zoom account'),
                    ),
                  if (me?.hasModule('feature.live.meet') == true)
                    const DropdownMenuItem(
                      value: 'google_meet',
                      child: Text('Google Meet'),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _provider = v!),
              ),
              const SizedBox(height: 18),
              if (_provider != 'edveo')
                TextFormField(
                  controller: _link,
                  enabled: !_saving,
                  keyboardType: TextInputType.url,
                  decoration: workspaceInput(
                    _provider == 'zoom'
                        ? 'Meeting link (optional)'
                        : 'Meeting link',
                  ),
                  validator: (v) {
                    if (_provider == 'zoom' && (v?.isEmpty ?? true)) {
                      return null;
                    }
                    final uri = Uri.tryParse(v?.trim() ?? '');
                    return uri?.scheme == 'https' && uri!.host.isNotEmpty
                        ? null
                        : 'Enter a secure meeting URL.';
                  },
                ),
              if (me?.hasCapability('live_session.notify') == true)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Notify enrolled learners'),
                  value: _notify,
                  onChanged: _saving
                      ? null
                      : (v) => setState(() => _notify = v ?? false),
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
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Scheduling…' : 'Schedule class'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
