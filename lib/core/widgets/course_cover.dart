import 'package:flutter/material.dart';
import 'workspace_widgets.dart';

/// A shared cover keeps creator and learner course surfaces consistent.
class CourseCover extends StatelessWidget {
  const CourseCover({super.key, this.url, this.aspectRatio = 16 / 9});
  final String? url;
  final double aspectRatio;
  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: aspectRatio,
    child: url?.isNotEmpty == true
        ? Image.network(
            url!,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const _CoverPlaceholder(),
            loadingBuilder: (_, child, progress) =>
                progress == null ? child : const _CoverPlaceholder(),
          )
        : const _CoverPlaceholder(),
  );
}

class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder();
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFFEDEBFA),
    child: ClipRect(
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            right: -34,
            top: -72,
            child: Transform.rotate(
              angle: -.65,
              child: Container(
                width: 165,
                height: 245,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(35),
                  color: workspaceBlue.withValues(alpha: .07),
                ),
              ),
            ),
          ),
          Positioned(
            left: -65,
            bottom: -100,
            child: Container(
              width: 190,
              height: 190,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: workspaceBlue.withValues(alpha: .09),
                  width: 28,
                ),
              ),
            ),
          ),
          Icon(
            Icons.auto_stories_outlined,
            size: 42,
            color: workspaceBlue.withValues(alpha: .7),
          ),
        ],
      ),
    ),
  );
}
