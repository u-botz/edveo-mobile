// The ink model of one board page, ported from the web room's `WhiteboardInk`
// (frontend/features/live-session/lib/whiteboard-ink.ts). Same rules, so a phone and a laptop
// agree on what is on the board: authorship survives erasing and undo, a student may only undo
// or edit their own ink, Clear is a teacher's, and undo reaches back at most 20 actions.

import 'dart:ui' show Offset;

import 'board_wire.dart';

const _undoLimit = 20;

enum InkKind { stroke, text, clear }

class InkAction {
  InkAction({
    required this.id,
    required this.author,
    required this.kind,
    this.tool = InkTool.pen,
    this.size = InkSize.medium,
    this.color = '#000000',
    List<Offset>? points,
    this.text = '',
    this.isMath = false,
    this.replaces,
    this.complete = false,
  }) : points = points ?? [];

  final String id;
  final BoardAuthor author;
  final InkKind kind;
  final InkTool tool;
  final InkSize size;
  final String color;
  final List<Offset> points;
  final String text;
  final bool isMath;

  /// For text: the earlier box this one edits or moves (`targetId`, `targetAuthor`).
  final (String, String)? replaces;
  bool undone = false;
  bool complete;

  Offset get point => points.isEmpty ? Offset.zero : points.first;
}

/// One command in arrival order: what was received, and the action it changed.
typedef InkCommand = ({Wire event, InkAction action});

/// The text boxes on show, oldest first: not undone, not replaced by an edit or move, not empty,
/// and not wiped by a later Clear — what the painter draws.
List<InkAction> visibleTexts(BoardInk ink) {
  final replaced = ink.replacedTexts();
  final seen = <InkAction>{};
  final out = <InkAction>[];
  for (final command in ink.commands) {
    final a = command.action;
    if (a.undone || !seen.add(a)) continue;
    if (a.kind == InkKind.clear) {
      out.clear();
    } else if (a.kind == InkKind.text &&
        !replaced.contains(a) &&
        a.text.trim().isNotEmpty) {
      out.add(a);
    }
  }
  return out;
}

class BoardInk {
  final List<InkAction> actions = [];
  final List<InkCommand> commands = [];
  final Map<(String, String), InkAction> _active = {};

  List<InkAction> _undoable(BoardAuthor author) {
    final eligible = actions
        .where(
          (a) =>
              a.complete &&
              !(a.kind == InkKind.stroke &&
                  a.tool == InkTool.line &&
                  a.points.length < 2) &&
              (author.canManage || a.author.identity == author.identity),
        )
        .toList();
    final recent = eligible.length > _undoLimit
        ? eligible.sublist(eligible.length - _undoLimit)
        : eligible;
    return recent.where((a) => !a.undone).toList();
  }

  /// What this author's next undo would remove: (targetId, targetAuthor).
  (String, String)? undoTarget(BoardAuthor author) {
    final list = _undoable(author);
    return list.isEmpty ? null : (list.last.id, list.last.author.identity);
  }

  /// Text boxes hidden by a live edit or move of them.
  Set<InkAction> replacedTexts() {
    final live = <(String, String)>{
      for (final a in actions)
        if (a.kind == InkKind.text && a.replaces != null && !a.undone)
          (a.replaces!.$2, a.replaces!.$1),
    };
    return {
      for (final a in actions)
        if (a.kind == InkKind.text && live.contains((a.author.identity, a.id)))
          a,
    };
  }

  void finishStrokes([String? identity]) {
    _active.removeWhere((key, a) {
      if (identity != null && a.author.identity != identity) return false;
      a.complete = true;
      return true;
    });
  }

  bool apply(Wire event, BoardAuthor author) {
    if (author.identity.isEmpty) return false;
    switch (event['t']) {
      case 'stroke_start':
        final key = (author.identity, event['id'] as String);
        if (actions.any((a) => a.author.identity == key.$1 && a.id == key.$2)) {
          return false;
        }
        final action = InkAction(
          id: key.$2,
          author: author,
          kind: InkKind.stroke,
          tool: inkToolOf(event['tool']),
          size: inkSizeOf(event['size']),
          color: event['color'] as String,
          points: [
            Offset(
              (event['x'] as num).toDouble(),
              (event['y'] as num).toDouble(),
            ),
          ],
        );
        actions.add(action);
        _active[key] = action;
        commands.add((event: event, action: action));
        return true;
      case 'stroke_point':
        final action = _active[(author.identity, event['id'] as String)];
        if (action == null || action.undone || action.kind != InkKind.stroke) {
          return false;
        }
        for (final p in (event['pts'] as List).cast<Map>()) {
          action.points.add(
            Offset((p['x'] as num).toDouble(), (p['y'] as num).toDouble()),
          );
        }
        commands.add((event: event, action: action));
        return true;
      case 'stroke_end':
        final action = _active.remove((author.identity, event['id'] as String));
        if (action == null) return false;
        action.complete = true;
        return true;
      case 'text':
        final id = event['id'] as String;
        if (actions.any(
          (a) => a.id == id && a.author.identity == author.identity,
        )) {
          return false;
        }
        final r = event['replaces'] as Map?;
        if (r != null) {
          final target = actions
              .where(
                (a) =>
                    a.kind == InkKind.text &&
                    a.id == r['targetId'] &&
                    a.author.identity == r['targetAuthor'],
              )
              .firstOrNull;
          if (target == null ||
              (!author.canManage && target.author.identity != author.identity)) {
            return false;
          }
        } else if ((event['text'] as String).trim().isEmpty) {
          return false;
        }
        final action = InkAction(
          id: id,
          author: author,
          kind: InkKind.text,
          color: event['color'] as String,
          size: inkSizeOf(event['size']),
          points: [
            Offset(
              (event['x'] as num).toDouble(),
              (event['y'] as num).toDouble(),
            ),
          ],
          text: event['text'] as String,
          isMath: event['format'] == 'math',
          replaces: r != null
              ? (r['targetId'] as String, r['targetAuthor'] as String)
              : null,
          complete: true,
        );
        actions.add(action);
        commands.add((event: event, action: action));
        return true;
      case 'clear':
        if (!author.canManage) return false;
        final id = event['id'] as String?;
        if (id != null &&
            actions.any(
              (a) => a.id == id && a.author.identity == author.identity,
            )) {
          return false;
        }
        finishStrokes();
        final action = InkAction(
          id: id ?? 'legacy-clear-${actions.length}',
          author: author,
          kind: InkKind.clear,
          complete: true,
        );
        actions.add(action);
        commands.add((event: event, action: action));
        return true;
      case 'undo':
        final targetId = event['targetId'] as String?;
        final targetAuthor = event['targetAuthor'] as String?;
        // A target-less undo used to mean "undo whoever went last"; never from a student.
        if ((targetId == null || targetAuthor == null) && !author.canManage) {
          return false;
        }
        final target = targetId != null && targetAuthor != null
            ? (targetId, targetAuthor)
            : undoTarget(author);
        if (target == null) return false;
        final action = _undoable(author)
            .where((a) => a.id == target.$1 && a.author.identity == target.$2)
            .firstOrNull;
        if (action == null) return false;
        action.undone = true;
        return true;
      default:
        return false;
    }
  }
}
