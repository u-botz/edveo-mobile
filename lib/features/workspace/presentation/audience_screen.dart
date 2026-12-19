import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/links.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../auth/presentation/me_providers.dart';
import '../../teacher_standalone/presentation/students_screen.dart';
import '../data/workspace_repository.dart';
import 'records_screen.dart';

class AudienceScreen extends ConsumerWidget {
  const AudienceScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentMeProvider);
    final leads =
        me?.hasCapability('lead_management.view') == true &&
        me!.hasModule('module.leads');
    final learners = me?.hasCapability('students.view') == true;
    if (!leads && !learners) {
      return const Scaffold(
        body: WorkspaceEmpty(
          title: 'Your teaching workspace',
          message:
              'Your role gives you access to courses and classes. Ask your academy owner for access to students.',
        ),
      );
    }
    if (!leads) return const StandaloneStudentsScreen();
    if (!learners) return const LeadsScreen();
    return const DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: PreferredSize(
          preferredSize: Size.fromHeight(106),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Students',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: workspaceInk,
                      ),
                    ),
                  ),
                ),
                TabBar(
                  tabs: [
                    Tab(text: 'Students'),
                    Tab(text: 'Leads'),
                  ],
                ),
              ],
            ),
          ),
        ),
        body: TabBarView(children: [StandaloneStudentsScreen(), LeadsScreen()]),
      ),
    );
  }
}

class LeadsScreen extends ConsumerStatefulWidget {
  const LeadsScreen({super.key});
  @override
  ConsumerState<LeadsScreen> createState() => _LeadsScreenState();
}

class _LeadsScreenState extends ConsumerState<LeadsScreen> {
  int _revision = 0;
  @override
  Widget build(BuildContext context) => RecordsScreen(
    key: ValueKey(_revision),
    title: 'Leads',
    path: '/api/tenant/leads',
    emptyMessage: 'Add an enquiry and follow up from your phone.',
    actions: [
      if (ref
              .watch(currentMeProvider)
              ?.hasCapability('lead_management.manage') ==
          true)
        IconButton(
          tooltip: 'Add lead',
          icon: const Icon(Icons.person_add_alt_1_rounded),
          onPressed: () async {
            final saved = await Navigator.of(context).push<bool>(
              MaterialPageRoute(builder: (_) => const _AddLeadScreen()),
            );
            if (saved == true && mounted) setState(() => _revision++);
          },
        ),
    ],
    itemBuilder: (context, row) => WorkspaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            jsonText(row['student_name'], 'Enquiry'),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
          ),
          const SizedBox(height: 6),
          Text(
            [
              jsonText(row['course_interested']),
              jsonText(row['pipeline_stage']).replaceAll('_', ' '),
            ].where((s) => s.isNotEmpty).join(' · '),
          ),
          if (jsonText(row['phone']).isNotEmpty ||
              jsonText(row['email']).isNotEmpty) ...[
            const SizedBox(height: 12),
            SelectableText(
              [
                jsonText(row['phone']),
                jsonText(row['email']),
              ].where((s) => s.isNotEmpty).join(' · '),
            ),
          ],
          if (jsonText(row['phone']).isNotEmpty)
            TextButton.icon(
              onPressed: () {
                final phone = jsonText(
                  row['phone'],
                ).replaceAll(RegExp(r'[^0-9]'), '');
                openExternal(context, 'https://wa.me/$phone');
              },
              icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
              label: const Text('Follow up on WhatsApp'),
            ),
        ],
      ),
    ),
  );
}

class _AddLeadScreen extends ConsumerStatefulWidget {
  const _AddLeadScreen();
  @override
  ConsumerState<_AddLeadScreen> createState() => _AddLeadScreenState();
}

class _AddLeadScreenState extends ConsumerState<_AddLeadScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(),
      _phone = TextEditingController(),
      _email = TextEditingController(),
      _interest = TextEditingController();
  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _interest]) {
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
      await ref.read(workspaceRepositoryProvider).post('/api/tenant/leads', {
        'student_name': _name.text.trim(),
        if (_phone.text.trim().isNotEmpty) 'phone': _phone.text.trim(),
        if (_email.text.trim().isNotEmpty) 'email': _email.text.trim(),
        if (_interest.text.trim().isNotEmpty)
          'course_interested': _interest.text.trim(),
      });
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
    appBar: AppBar(title: const Text('Add a lead')),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextFormField(
            controller: _name,
            enabled: !_saving,
            decoration: workspaceInput('Name'),
            maxLength: 255,
            validator: (v) =>
                v == null || v.trim().isEmpty ? 'Enter a name.' : null,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _phone,
            enabled: !_saving,
            decoration: workspaceInput('Phone with country code'),
            keyboardType: TextInputType.phone,
            maxLength: 30,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _email,
            enabled: !_saving,
            decoration: workspaceInput('Email'),
            keyboardType: TextInputType.emailAddress,
            maxLength: 255,
            validator: (v) =>
                v != null &&
                    v.isNotEmpty &&
                    !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v)
                ? 'Enter a valid email.'
                : null,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _interest,
            enabled: !_saving,
            decoration: workspaceInput('Interested in'),
            maxLength: 255,
          ),
          const SizedBox(height: 20),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.red)),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving…' : 'Save lead'),
          ),
        ],
      ),
    ),
  );
}
