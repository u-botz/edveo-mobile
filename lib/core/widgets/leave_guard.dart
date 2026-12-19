import 'package:flutter/material.dart';

/// Asks "Leave without saving?" when Back is pressed while [dirty] says there are unsaved
/// changes. Saving screens close themselves with Navigator.pop, which this does not stop.
class LeaveGuard extends StatelessWidget {
  const LeaveGuard({
    super.key,
    required this.dirty,
    required this.child,
    this.message = 'What you typed here will be lost.',
  });

  final bool Function() dirty;
  final String message;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          if (dirty()) {
            final leave = await showDialog<bool>(
              context: context,
              builder: (d) => AlertDialog(
                title: const Text('Leave without saving?'),
                content: Text(message),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Keep editing')),
                  TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Leave')),
                ],
              ),
            );
            if (leave != true) return;
          }
          if (context.mounted) Navigator.of(context).pop();
        },
        child: child,
      );
}
