import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/widgets/edveo_brand.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../data/entry_role.dart';

class RoleSelectionScreen extends StatelessWidget {
  const RoleSelectionScreen({super.key, this.academySlug});
  final String? academySlug;

  void _choose(BuildContext context, EntryRole role) {
    final hasAcademy = academySlug != null;
    context.push(
      Uri(
        path: hasAcademy
            ? '/login'
            : role == EntryRole.educator
            ? '/educator'
            : '/academy',
        queryParameters: {
          'entry': role.name,
          if (hasAcademy) 'tenant': academySlug!,
        },
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const EdveoBrand(height: 34),
                const SizedBox(height: 48),
                const Text(
                  'How will you\nuse Edveo?',
                  style: TextStyle(
                    fontSize: 36,
                    height: 1.12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1.1,
                    color: workspaceInk,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Choose your experience to get started.',
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.6,
                    color: Color(0xFF686978),
                  ),
                ),
                const SizedBox(height: 32),
                _RoleCard(
                  title: 'I’m an educator',
                  description: 'For creators, coaches, and online educators.',
                  icon: Icons.auto_stories_outlined,
                  onTap: () => _choose(context, EntryRole.educator),
                ),
                const SizedBox(height: 16),
                _RoleCard(
                  title: 'I’m a student',
                  description:
                      'Learn, join live classes, and grow your skills.',
                  icon: Icons.play_circle_outline_rounded,
                  onTap: () => _choose(context, EntryRole.student),
                ),
                const SizedBox(height: 24),
                const Text(
                  'You can change this before signing in.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: Color(0xFF686978),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.title,
    required this.description,
    required this.icon,
    required this.onTap,
  });
  final String title, description;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: WorkspaceCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1EFFB),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: workspaceBlue, size: 26),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: workspaceInk,
                        letterSpacing: -.3,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      description,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.6,
                        color: Color(0xFF686978),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Padding(
                padding: EdgeInsets.only(top: 5),
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: Color(0xFF686978),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
