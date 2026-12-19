import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../auth/presentation/me_providers.dart';
import '../data/live_classes.dart';
import 'live_room_screen.dart';
import 'schedule_class_screen.dart';

class LiveClassesScreen extends ConsumerStatefulWidget {
  const LiveClassesScreen({super.key, this.creator = false});
  final bool creator;
  @override
  ConsumerState<LiveClassesScreen> createState() => _LiveClassesScreenState();
}

class _LiveClassesScreenState extends ConsumerState<LiveClassesScreen> {
  String _filter = 'Upcoming';
  @override
  Widget build(BuildContext context) {
    final provider = liveClassesProvider(widget.creator);
    final canSchedule =
        widget.creator &&
        (ref.watch(currentMeProvider)?.hasCapability('live_session.manage') ==
                true ||
            (ref
                        .watch(currentMeProvider)
                        ?.hasCapability('live_session.group.host') ==
                    true &&
                ref
                        .watch(currentMeProvider)
                        ?.hasModule('feature.live.webinar') ==
                    true));
    return Scaffold(
      backgroundColor: workspaceBackground,
      appBar: AppBar(
        title: const Text('Live'),
        actions: [
          IconButton(
            tooltip: 'Refresh classes',
            onPressed: () => ref.invalidate(provider),
            icon: const Icon(Icons.refresh_rounded),
          ),
          if (canSchedule)
            IconButton(
              tooltip: 'Schedule a class',
              onPressed: () async {
                final saved = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => const ScheduleClassScreen(),
                  ),
                );
                if (saved == true) ref.invalidate(provider);
              },
              icon: const Icon(Icons.add_rounded),
            ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
            child: Text(
              widget.creator
                  ? 'Show up. Share what you know.'
                  : 'Your next class starts here.',
              style: const TextStyle(color: Color(0xFF53627B), fontSize: 16),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              children: [
                for (final filter in ['Upcoming', 'Past'])
                  ChoiceChip(
                    label: Text(filter),
                    selected: _filter == filter,
                    onSelected: (_) => setState(() => _filter = filter),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: WorkspaceState(
              value: ref.watch(provider),
              onRetry: () => ref.invalidate(provider),
              builder: (classes) {
                final visible =
                    classes
                        .where((c) => _filter == 'Past' ? c.ended : !c.ended)
                        .toList()
                      ..sort(
                        (a, b) => _filter == 'Past'
                            ? (b.startsAt ?? DateTime(0)).compareTo(
                                a.startsAt ?? DateTime(0),
                              )
                            : (a.startsAt ?? DateTime(9999)).compareTo(
                                b.startsAt ?? DateTime(9999),
                              ),
                      );
                return RefreshIndicator(
                  onRefresh: () => ref.refresh(provider.future),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (visible.isEmpty)
                        WorkspaceEmpty(
                          icon: Icons.videocam_outlined,
                          title: _filter == 'Past'
                              ? 'No past classes'
                              : 'Space for your next live session',
                          message: widget.creator
                              ? 'Schedule a class for one of your courses.'
                              : 'Your educator’s scheduled classes will appear here.',
                        ),
                      for (final session in visible)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: WorkspaceCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      session.status == 'live_now'
                                          ? Icons.sensors
                                          : Icons.calendar_today_outlined,
                                      color: workspaceBlue,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        session.status == 'live_now'
                                            ? 'LIVE NOW'
                                            : session.startsAt == null
                                            ? 'Time to be announced'
                                            : DateFormat(
                                                'EEE, d MMM · h:mm a',
                                              ).format(
                                                session.startsAt!.toLocal(),
                                              ),
                                        style: const TextStyle(
                                          color: workspaceBlue,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  session.title,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: workspaceInk,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  [
                                    session.course,
                                    '${session.minutes} min',
                                  ].where((s) => s.isNotEmpty).join(' · '),
                                ),
                                if (!session.ended) ...[
                                  const SizedBox(height: 18),
                                  SizedBox(
                                    width: double.infinity,
                                    child: FilledButton.icon(
                                      onPressed: () => pushWorkspace(
                                        context,
                                        LiveRoomScreen(
                                          session: session,
                                          creator: widget.creator,
                                        ),
                                      ),
                                      icon: const Icon(Icons.videocam_outlined),
                                      label: Text(
                                        widget.creator
                                            ? 'Open class'
                                            : 'Join class',
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
