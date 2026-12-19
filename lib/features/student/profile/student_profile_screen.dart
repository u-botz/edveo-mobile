import 'package:dio/dio.dart';
import 'package:edveo/core/links.dart';
import 'package:edveo/core/storage/token_storage.dart';
import 'package:edveo/features/auth/data/auth_repository.dart';
import 'package:edveo/features/auth/presentation/delete_account_screen.dart';
import 'package:edveo/features/auth/presentation/me_providers.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart';
import 'package:edveo/features/student/exams/data/exam_backup.dart';
import 'package:edveo/features/teacher_standalone/more/presentation/change_password_screen.dart';
import 'package:edveo/features/teacher_standalone/more/presentation/notification_preferences_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

const _accent = Color(0xFF6154D9);
const _ink = Color(0xFF111827);
const _muted = Color(0xFF6B7280);
const _line = Color(0xFFE5E7EB);
const _red = Color(0xFFDC2626);

/// `GET /api/mobile/student/profile` (GetStudentProfileUseCase).
class StudentProfile {
  StudentProfile.fromJson(Map<String, dynamic> d)
      : firstName = J.str(J.map(d['user'])['first_name']),
        lastName = J.str(J.map(d['user'])['last_name']),
        email = J.str(J.map(d['user'])['email']),
        phone = J.strOrNull(J.map(d['user'])['phone']),
        bio = J.strOrNull(J.map(d['user'])['bio']),
        avatarUrl = J.strOrNull(J.map(d['user'])['avatar_url']),
        batch = J.strOrNull(J.map(d['batch'])['name']),
        streak = J.integer(J.map(d['stats'])['day_streak']),
        courses = J.integer(J.map(d['stats'])['courses_enrolled']),
        avgScore = J.intOrNull(J.map(d['stats'])['avg_score_pct']),
        certificates = J.integer(J.map(d['stats'])['certificates_earned']);

  final String firstName;
  final String lastName;
  final String email;
  final String? phone;
  final String? bio;
  final String? avatarUrl;
  final String? batch;
  final int streak;
  final int courses;
  final int? avgScore;
  final int certificates;

  String get fullName => '$firstName $lastName'.trim();
  String get initials => fullName.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).take(2).map((p) => p[0].toUpperCase()).join();
}

final studentProfileProvider = FutureProvider.autoDispose<StudentProfile>((ref) async {
  final res = await ref.read(studentDioProvider).get<Object?>('/api/mobile/student/profile');
  return StudentProfile.fromJson(J.map(J.map(res.data)['data']));
});

/// The student's Profile tab: who they are, their numbers, account settings and log out.
class StudentProfileScreen extends ConsumerStatefulWidget {
  const StudentProfileScreen({super.key});

  @override
  ConsumerState<StudentProfileScreen> createState() => _StudentProfileScreenState();
}

/// Asks, then logs the student out (Profile and the ☰ menu).
Future<void> confirmAndLogOut(BuildContext context, WidgetRef ref, {VoidCallback? onStart}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Log out?'),
      content: const Text('You can log in again any time.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _red),
          onPressed: () => Navigator.pop(d, true),
          child: const Text('Log out'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  onStart?.call();
  // Same as the teacher's More → Log Out: the local session is cleared even when the call fails.
  await ref.read(authRepositoryProvider).mobileLogout();
  ref.read(currentMeProvider.notifier).state = null;
  await TokenStorage.clearSession();
  // The next student on this phone must not inherit unsent exam answers.
  await ref.read(examBackupProvider).clearAll();
  if (context.mounted) context.go('/');
}

class _StudentProfileScreenState extends ConsumerState<StudentProfileScreen> {
  bool _loggingOut = false;
  bool _uploading = false;

  void _say(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _logout() => confirmAndLogOut(context, ref, onStart: () => setState(() => _loggingOut = true));

  Future<void> _changePhoto() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1024, imageQuality: 85);
    if (file == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      await ref.read(studentDioProvider).post<Object?>(
            '/api/mobile/student/profile/avatar',
            data: FormData.fromMap({'avatar': await MultipartFile.fromFile(file.path, filename: file.name)}),
          );
      ref.invalidate(studentProfileProvider);
    } catch (e) {
      if (mounted) _say(apiMessage(e));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _edit(StudentProfile p) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _EditSheet(profile: p),
    );
    if (saved == true) {
      ref.invalidate(studentProfileProvider);
      if (mounted) _say('Profile saved.');
    }
  }

  void _push(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(studentProfileProvider);
    final me = ref.watch(currentMeProvider);
    return Scaffold(
      backgroundColor: const Color(0xFFF9FAFB),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: _accent,
          onRefresh: () => ref.refresh(studentProfileProvider.future).then((_) {}, onError: (_) {}),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
            children: [
              const Text('Profile',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _ink, letterSpacing: -0.4)),
              const SizedBox(height: 14),
              async.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator(color: _accent)),
                ),
                // Log out stays reachable below even when the profile can't load.
                error: (e, _) => _Card(
                  child: Column(children: [
                    Text(apiMessage(e), textAlign: TextAlign.center, style: const TextStyle(color: _muted)),
                    TextButton(onPressed: () => ref.invalidate(studentProfileProvider), child: const Text('Try again')),
                  ]),
                ),
                data: (p) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _Card(
                    child: Row(children: [
                      GestureDetector(
                        onTap: _uploading ? null : _changePhoto,
                        child: Stack(children: [
                          _Avatar(profile: p),
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: const BoxDecoration(color: _accent, shape: BoxShape.circle),
                              child: _uploading
                                  ? const SizedBox(
                                      width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                  : const Icon(Icons.camera_alt_rounded, size: 12, color: Colors.white),
                            ),
                          ),
                        ]),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(p.fullName.isEmpty ? 'Student' : p.fullName,
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
                          const SizedBox(height: 2),
                          Text(
                            [if (p.batch != null) p.batch!, if (me != null) me.tenant.name].join(' · '),
                            style: const TextStyle(fontSize: 12.5, color: _muted),
                          ),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  _Card(
                    child: Row(children: [
                      _Stat('${p.courses}', 'Courses'),
                      _Stat(p.avgScore == null ? '—' : '${p.avgScore}%', 'Avg score'),
                      _Stat('${p.streak}', 'Day streak'),
                      _Stat('${p.certificates}', 'Certificates'),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  _Card(
                    padding: EdgeInsets.zero,
                    child: Column(children: [
                      _Info(Icons.mail_outline_rounded, 'Email', p.email),
                      if (p.phone != null) _Info(Icons.phone_outlined, 'Phone', p.phone!),
                      if (p.bio != null) _Info(Icons.notes_rounded, 'About', p.bio!),
                      _Row(Icons.edit_outlined, 'Edit profile', () => _edit(p)),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(height: 12),
              _Card(
                padding: EdgeInsets.zero,
                child: Column(children: [
                  _Row(Icons.lock_outline_rounded, 'Change password', () => _push(const ChangePasswordScreen())),
                  _Row(Icons.notifications_none_rounded, 'Notifications',
                      () => _push(const NotificationPreferencesScreen())),
                  _Row(Icons.person_remove_outlined, 'Delete account', () => _push(const DeleteAccountScreen())),
                  _Row(Icons.privacy_tip_outlined, 'Privacy policy', () => openExternal(context, privacyPolicyUrl)),
                  _Row(Icons.description_outlined, 'Terms of service', () => openExternal(context, termsUrl)),
                ]),
              ),
              const SizedBox(height: 12),
              _Card(
                padding: EdgeInsets.zero,
                child: ListTile(
                  onTap: _loggingOut ? null : _logout,
                  leading: _loggingOut
                      ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.logout_rounded, color: _red),
                  title: const Text('Log out', style: TextStyle(color: _red, fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(height: 24),
              const Center(child: Text('powered by edveo', style: TextStyle(fontSize: 11, color: Color(0xFF9CA3AF)))),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditSheet extends ConsumerStatefulWidget {
  const _EditSheet({required this.profile});

  final StudentProfile profile;

  @override
  ConsumerState<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends ConsumerState<_EditSheet> {
  final _form = GlobalKey<FormState>();
  late final _first = TextEditingController(text: widget.profile.firstName);
  late final _last = TextEditingController(text: widget.profile.lastName);
  late final _phone = TextEditingController(text: widget.profile.phone ?? '');
  late final _bio = TextEditingController(text: widget.profile.bio ?? '');
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_first, _last, _phone, _bio]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? orNull(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    try {
      // Only these fields: leaving exam_id(s) out keeps the student's exam choice as it is.
      await ref.read(studentDioProvider).put<Object?>('/api/mobile/student/profile', data: {
        'first_name': _first.text.trim(),
        'last_name': _last.text.trim(),
        'phone': orNull(_phone),
        'bio': orNull(_bio),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = apiMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String? required(String? v) => (v ?? '').trim().isEmpty ? 'Required' : null;
    InputDecoration deco(String label) => InputDecoration(labelText: label, border: const OutlineInputBorder());
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Edit profile', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _ink)),
            const SizedBox(height: 16),
            TextFormField(
                controller: _first, decoration: deco('First name'), validator: required, maxLength: 100,
                textCapitalization: TextCapitalization.words),
            const SizedBox(height: 8),
            TextFormField(
                controller: _last, decoration: deco('Last name'), validator: required, maxLength: 100,
                textCapitalization: TextCapitalization.words),
            const SizedBox(height: 8),
            TextFormField(
                controller: _phone, decoration: deco('Phone'), keyboardType: TextInputType.phone, maxLength: 30),
            const SizedBox(height: 8),
            TextFormField(controller: _bio, decoration: deco('About you'), minLines: 2, maxLines: 4, maxLength: 500),
            if (_error != null) Text(_error!, style: const TextStyle(color: _red)),
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _accent, padding: const EdgeInsets.symmetric(vertical: 14)),
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Saving…' : 'Save'),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.profile});

  final StudentProfile profile;

  @override
  Widget build(BuildContext context) {
    final initials = CircleAvatar(
      radius: 30,
      backgroundColor: _accent,
      child: Text(profile.initials.isEmpty ? '?' : profile.initials,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18)),
    );
    if (profile.avatarUrl == null) return initials;
    // The photo link can expire; fall back to initials when it does.
    return ClipOval(
      child: Image.network(profile.avatarUrl!, width: 60, height: 60, fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => initials),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding = const EdgeInsets.all(16)});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _line)),
        child: child,
      );
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(children: [
          Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 11, color: _muted), textAlign: TextAlign.center),
        ]),
      );
}

class _Info extends StatelessWidget {
  const _Info(this.icon, this.label, this.value);

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon, color: _accent),
        title: Text(label, style: const TextStyle(fontSize: 12, color: _muted)),
        subtitle: Text(value, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: _ink)),
      );
}

class _Row extends StatelessWidget {
  const _Row(this.icon, this.label, this.onTap);

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        onTap: onTap,
        leading: Icon(icon, color: _accent),
        title: Text(label, style: const TextStyle(fontWeight: FontWeight.w700, color: _ink)),
        trailing: const Icon(Icons.chevron_right_rounded, color: Color(0xFFC7CDD6)),
      );
}
