import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/widgets/edveo_brand.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../data/creator_link.dart';
import '../data/entry_role.dart';

class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key, this.entryRole = EntryRole.student});
  final EntryRole entryRole;
  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  final _link = TextEditingController();
  final _form = GlobalKey<FormState>();
  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  void _continue() {
    if (!_form.currentState!.validate()) return;
    context.go(
      Uri(
        path: '/login',
        queryParameters: {
          'tenant': creatorSlugFromInput(_link.text)!,
          'entry': widget.entryRole.name,
        },
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    appBar: AppBar(
      backgroundColor: Colors.white,
      title: Text(
        widget.entryRole == EntryRole.educator ? 'Educator' : 'Student',
      ),
      leading: IconButton(
        tooltip: 'Change role',
        onPressed: () => context.go('/'),
        icon: const Icon(Icons.arrow_back_rounded),
      ),
    ),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const EdveoBrand(height: 34),
                  const SizedBox(height: 48),
                  Text(
                    widget.entryRole == EntryRole.educator
                        ? 'Your knowledge.\nYour next chapter.'
                        : 'Ready for your\nnext lesson?',
                    style: TextStyle(
                      fontSize: 36,
                      height: 1.12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1.3,
                      color: workspaceInk,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    widget.entryRole == EntryRole.educator
                        ? 'Manage your courses, connect with learners, and grow your online academy.'
                        : 'Enter the academy link or code shared by your educator.',
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.6,
                      color: Color(0xFF53627B),
                    ),
                  ),
                  const SizedBox(height: 32),
                  WorkspaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Open your academy',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: workspaceInk,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          widget.entryRole == EntryRole.educator
                              ? 'Sign in to your educator workspace.'
                              : 'Pick up where you left off.',
                          style: TextStyle(color: Color(0xFF53627B)),
                        ),
                        const SizedBox(height: 20),
                        TextFormField(
                          controller: _link,
                          autocorrect: false,
                          textInputAction: TextInputAction.go,
                          decoration: workspaceInput(
                            'Academy link or code',
                            hint: 'yourbrand.edveo.co',
                          ),
                          validator: (v) =>
                              creatorSlugFromInput(v ?? '') == null
                              ? 'Enter an Edveo academy link or code.'
                              : null,
                          onFieldSubmitted: (_) => _continue(),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _continue,
                          icon: const Icon(Icons.arrow_forward_rounded),
                          label: const Text('Continue'),
                        ),
                        TextButton(
                          onPressed: () => context.push(
                            '/find?entry=${widget.entryRole.name}',
                          ),
                          child: Text(
                            widget.entryRole == EntryRole.educator
                                ? 'Find my academy'
                                : 'Find a creator or academy',
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.entryRole == EntryRole.educator) ...[
                    const SizedBox(height: 24),
                    const Text(
                      'Ready to share what you know?',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: workspaceInk,
                      ),
                    ),
                    const SizedBox(height: 4),
                    TextButton.icon(
                      onPressed: () => context.push('/educator'),
                      icon: const Icon(Icons.add_business_outlined),
                      label: const Text('Create educator account'),
                    ),
                  ],
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
