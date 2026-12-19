import 'package:flutter/material.dart';

class HomeTopBar extends StatelessWidget {
  final String displayName;
  final String initials;
  final Color avatarColor;
  final VoidCallback? onBellTap;
  final VoidCallback? onMenuTap;

  const HomeTopBar({
    super.key,
    required this.displayName,
    required this.initials,
    this.avatarColor = const Color(0xFF16A34A),
    this.onBellTap,
    this.onMenuTap,
  });

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 12) return 'Good morning';
    if (hour >= 12 && hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  String _date() {
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final now = DateTime.now();
    return '${days[now.weekday - 1]}, ${now.day} ${months[now.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final firstName = displayName.split(' ').first;
    final topPadding = MediaQuery.of(context).padding.top;

    return Container(
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(16, topPadding + 20, 16, 12),
      child: Row(
        children: [
          if (onMenuTap != null) ...[
            IconButton(
              tooltip: 'Menu',
              onPressed: onMenuTap,
              icon: const Icon(Icons.menu_rounded, size: 26),
            ),
            const SizedBox(width: 4),
          ],
          // Avatar — left
          CircleAvatar(
            radius: 22,
            backgroundColor: avatarColor,
            child: Text(
              initials,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          ),
          const SizedBox(width: 12),
          // Date + greeting — centre
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _date(),
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF6B7280),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_greeting()}, $firstName',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF111827),
                    letterSpacing: -0.2,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (onBellTap != null)
            IconButton.outlined(
              tooltip: 'Notifications',
              onPressed: onBellTap,
              icon: const Icon(Icons.notifications_outlined, size: 21),
            ),
        ],
      ),
    );
  }
}
