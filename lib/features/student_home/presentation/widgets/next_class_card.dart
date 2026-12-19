import 'dart:async';

import 'package:edveo/features/student_home/data/models/student_home_live_session_model.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../workspace/data/live_classes.dart';
import '../../../workspace/presentation/live_room_screen.dart';
import '../../../../core/widgets/workspace_widgets.dart';

/// When a class ends: its start plus its length (an hour when the length is unknown).
DateTime nextClassEnd(DateTime start, int? minutes) =>
    start.toLocal().add(Duration(minutes: minutes != null && minutes > 0 ? minutes : 60));

/// "Starting now", "In 25 min", "In 3h 10m", "Tomorrow 4:00 PM", "Sat 14 Dec, 4:00 PM",
/// "Live now" between start and end, "Ended" after.
String nextClassCountdown(DateTime start, int? minutes, DateTime now) {
  final local = start.toLocal();
  if (!now.isBefore(nextClassEnd(start, minutes))) return 'Ended';
  final diff = local.difference(now);
  if (diff.isNegative) return 'Live now';
  if (diff.inMinutes < 1) return 'Starting now';
  if (diff.inMinutes < 60) return 'In ${diff.inMinutes} min';
  if (diff.inHours < 24) return 'In ${diff.inHours}h ${diff.inMinutes % 60}m';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final time = DateFormat('h:mm a').format(local);
  return day.difference(today).inDays == 1
      ? 'Tomorrow $time'
      : '${DateFormat('EEE d MMM').format(local)}, $time';
}

class NextClassCard extends StatefulWidget {
  final StudentHomeLiveSessionModel session;

  const NextClassCard({super.key, required this.session});

  @override
  State<NextClassCard> createState() => _NextClassCardState();
}

class _NextClassCardState extends State<NextClassCard> {
  late Timer _timer;
  late String _countdownText;

  @override
  void initState() {
    super.initState();
    _countdownText = _countdown(widget.session.scheduledAt);
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => _countdownText = _countdown(widget.session.scheduledAt));
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  String _countdown(DateTime scheduledAt) => nextClassCountdown(
      scheduledAt, widget.session.durationMinutes, DateTime.now());

  // "4:00 – 5:30 PM"
  String _timeRange(DateTime start, int? durationMinutes) {
    String fmt(DateTime dt, {bool showPeriod = false}) {
      final h = dt.hour;
      final m = dt.minute;
      final period = h >= 12 ? 'PM' : 'AM';
      final hour = h > 12 ? h - 12 : (h == 0 ? 12 : h);
      final min = m.toString().padLeft(2, '0');
      return showPeriod ? '$hour:$min $period' : '$hour:$min';
    }

    final local = start.toLocal();
    if (durationMinutes == null || durationMinutes <= 0) return fmt(local, showPeriod: true);
    final end = local.add(Duration(minutes: durationMinutes));
    return '${fmt(local)} – ${fmt(end, showPeriod: true)}';
  }

  void _joinClass() {
    final s = widget.session;
    pushWorkspace(context, LiveRoomScreen(session: LiveClass(id: s.id, title: s.title, status: s.status, startsAt: s.scheduledAt, minutes: s.durationMinutes ?? 60)));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final now = DateTime.now();
    // Past its end time the class is over, even if the server hasn't closed it yet.
    final over = !now.isBefore(nextClassEnd(s.scheduledAt, s.durationMinutes));
    final isLive = !over && s.scheduledAt.toLocal().isBefore(now);
    final canJoin = !over && !{'ended', 'cancelled'}.contains(s.status);
    final timeRange = _timeRange(s.scheduledAt, s.durationMinutes);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF6154D9), Color(0xFF7568E8)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          padding: const EdgeInsets.all(18),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Watermark icon — back layer
              Positioned(
                right: -12,
                top: -12,
                child: Icon(
                  Icons.school_rounded,
                  size: 90,
                  color: Colors.white.withValues(alpha: 0.08),
                ),
              ),

              // Content
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Label row
                  Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: Color(0xFFFFD700),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'NEXT CLASS · $_countdownText'.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Course title
                  Text(
                    s.title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: -0.3,
                      height: 1.2,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),

                  // Instructor + time range
                  Text(
                    [
                      if (s.instructorName != null && s.instructorName!.isNotEmpty)
                        s.instructorName!,
                      timeRange,
                    ].join(' · '),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: Colors.white70,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 16),

                  // Buttons
                  Row(
                    children: [
                      // Join class — functional
                      ElevatedButton.icon(
                        onPressed: canJoin ? _joinClass : null,
                        icon: const Icon(Icons.play_arrow_rounded, size: 16),
                        label: Text(isLive ? 'Join now' : 'Join class'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          disabledBackgroundColor: Colors.white30,
                          foregroundColor: const Color(0xFF6154D9),
                          disabledForegroundColor: Colors.white60,
                          elevation: 0,
                          textStyle: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
