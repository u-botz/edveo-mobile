// Paints one board page, matching the web room's `WhiteboardInkRenderer`
// (frontend/features/live-session/lib/whiteboard-ink.ts): one transparent layer per author, an
// author's eraser touching only their own layer while a teacher's eraser touches every layer,
// teacher ink composited above student ink, and Clear wiping everything drawn before it.

import 'package:flutter/material.dart';

import 'board_ink.dart';
import 'board_wire.dart';

const _widths = {
  InkTool.pen: {InkSize.thin: 2.0, InkSize.medium: 4.0, InkSize.thick: 9.0},
  InkTool.line: {InkSize.thin: 2.0, InkSize.medium: 4.0, InkSize.thick: 9.0},
  InkTool.highlighter: {
    InkSize.thin: 10.0,
    InkSize.medium: 18.0,
    InkSize.thick: 32.0,
  },
  InkTool.eraser: {
    InkSize.thin: 12.0,
    InkSize.medium: 24.0,
    InkSize.thick: 56.0,
  },
};

const _textPx = {InkSize.thin: 28.0, InkSize.medium: 40.0, InkSize.thick: 60.0};

double inkWidth(InkTool tool, InkSize size) => _widths[tool]![size]!;

TextPainter _layoutText(InkAction action) => TextPainter(
  text: TextSpan(
    text: action.text,
    style: TextStyle(
      color: cssColor(action.color),
      fontSize: _textPx[action.size]!,
      height: 1.2,
    ),
  ),
  textDirection: TextDirection.ltr,
)..layout();

/// Where a text box sits on the board, for tapping and dragging it.
Rect textBounds(InkAction action) => action.point & _layoutText(action).size;

/// A CSS colour as the web sends it (`#rgb`, `#rrggbb`); anything else is black.
Color cssColor(String value) {
  var hex = value.trim().replaceFirst('#', '');
  if (hex.length == 3) hex = hex.split('').map((c) => '$c$c').join();
  final v = hex.length == 6 ? int.tryParse(hex, radix: 16) : null;
  return v == null ? Colors.black : Color(0xFF000000 | v);
}

class _Layer {
  _Layer(this.author);

  final BoardAuthorRef author;
  final List<InkAction> actions = [];
}

/// Identity and role of a layer's owner.
typedef BoardAuthorRef = ({String identity, bool canManage});

class BoardPainter extends CustomPainter {
  BoardPainter({
    required this.ink,
    required this.revision,
    this.pointer,
    this.blankBackground = true,
    this.linePreview,
    this.lineColor = '#000000',
    this.lineSize = InkSize.medium,
  });

  final BoardInk ink;

  /// The controller's change counter: a new value means repaint.
  final int revision;
  final Offset? pointer;

  /// A straight line still being dragged, drawn on top and never sent until it is let go.
  final (Offset, Offset)? linePreview;
  final String lineColor;
  final InkSize lineSize;

  /// White under the ink, unless a slide image sits behind it.
  final bool blankBackground;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / boardWidth;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (blankBackground) {
      canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    }
    canvas.scale(scale);

    // Replay in arrival order, as the web does, to decide which layer each action lands on.
    final layers = <String, _Layer>{};
    final replaced = ink.replacedTexts();
    final seen = <InkAction>{};
    for (final command in ink.commands) {
      final action = command.action;
      if (action.undone || !seen.add(action)) continue;
      switch (action.kind) {
        case InkKind.clear:
          layers.clear();
        case InkKind.stroke:
          final own = layers.putIfAbsent(
            action.author.identity,
            () => _Layer((
              identity: action.author.identity,
              canManage: action.author.canManage,
            )),
          );
          final targets =
              action.tool == InkTool.eraser && action.author.canManage
              ? layers.values
              : [own];
          for (final layer in targets) {
            layer.actions.add(action);
          }
        case InkKind.text:
          if (replaced.contains(action) || action.text.trim().isEmpty) continue;
          layers
              .putIfAbsent(
                action.author.identity,
                () => _Layer((
                  identity: action.author.identity,
                  canManage: action.author.canManage,
                )),
              )
              .actions
              .add(action);
      }
    }

    final ordered = layers.values.toList()
      ..sort((a, b) {
        final byRole = (a.author.canManage ? 1 : 0).compareTo(
          b.author.canManage ? 1 : 0,
        );
        return byRole != 0
            ? byRole
            : a.author.identity.compareTo(b.author.identity);
      });
    final bounds = const Offset(0, 0) & const Size(boardWidth, boardHeight);
    for (final layer in ordered) {
      canvas.saveLayer(bounds, Paint());
      for (final action in layer.actions) {
        if (action.kind == InkKind.text) {
          _text(canvas, action);
        } else {
          _stroke(canvas, action);
        }
      }
      canvas.restore();
    }

    if (linePreview case final line?) {
      canvas.drawLine(
        line.$1,
        line.$2,
        Paint()
          ..color = cssColor(lineColor)
          ..strokeWidth = inkWidth(InkTool.line, lineSize)
          ..strokeCap = StrokeCap.round,
      );
    }

    final p = pointer;
    if (p != null) {
      canvas.drawCircle(
        p,
        10,
        Paint()..color = cssColor(boardPointerColor).withValues(alpha: 0.85),
      );
    }
    canvas.restore();
  }

  void _stroke(Canvas canvas, InkAction action) {
    final points = action.points;
    if (points.isEmpty || (action.tool == InkTool.line && points.length < 2)) {
      return;
    }
    final width = inkWidth(action.tool, action.size);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    if (action.tool == InkTool.eraser) {
      paint
        ..blendMode = BlendMode.clear
        ..color = Colors.black;
    } else {
      final c = cssColor(action.color);
      paint.color = action.tool == InkTool.highlighter
          ? c.withValues(alpha: 0.35)
          : c;
    }
    if (points.length == 1) {
      canvas.drawCircle(
        points.first,
        width / 2,
        paint..style = PaintingStyle.fill,
      );
      return;
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, paint);
  }

  void _text(Canvas canvas, InkAction action) =>
      _layoutText(action).paint(canvas, action.point);

  @override
  bool shouldRepaint(BoardPainter old) =>
      old.revision != revision ||
      old.ink != ink ||
      old.pointer != pointer ||
      old.blankBackground != blankBackground ||
      old.linePreview != linePreview;
}
