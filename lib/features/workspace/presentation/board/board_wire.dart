// The live room's whiteboard wire format, ported from the web room
// (frontend/features/live-session/lib/data-channel/{topics,wire-types,parsers}.ts).
//
// The web and this app share rooms, so this is a protocol, not an implementation detail: a field
// spelled or ordered differently here is a phone whose ink the laptop silently drops. Messages are
// plain JSON maps, normalised by [parseWire] into the same shape and key order the web parser
// produces, because the web compares a packet's event with its journal entry as JSON text.

/// Strokes, text, pointer, page turns — everything drawn.
const whiteboardTopic = 'edveo-whiteboard';

/// History requests, version notes and snapshots between devices.
const whiteboardSyncTopic = 'edveo-whiteboard-sync';

/// The board's coordinate space. Every x/y on the wire is in it, whatever the screen size.
/// 16:9 — the web's CANVAS_WIDTH × CANVAS_HEIGHT (WhiteboardOverlay.tsx); it was 1200 × 800.
const boardWidth = 1200.0;
const boardHeight = 675.0;

/// The pen colours, the web board's `WHITEBOARD_COLORS`.
const boardColors = [
  '#000000',
  '#ef4444',
  '#2563eb',
  '#16a34a',
  '#f59e0b',
  '#7c3aed',
];

/// The other person's pointer, the web's `POINTER_COLOR`.
const boardPointerColor = '#f97316';

const whiteboardTextMax = 500;

/// A straight line shorter than this (board px) is a tap, not a line — the web's MIN_LINE_LENGTH.
const minLineLength = 3.0;
const whiteboardMaxBoardPages = 30;

/// Points per stroke_point packet. A live packet carries them twice (event + journal entry); 100
/// keeps it under LiveKit's 15 KiB payload, as on the web.
const strokeBatchPoints = 100;

typedef Wire = Map<String, dynamic>;

/// Ink tools, as named on the wire.
enum InkTool { pen, highlighter, eraser, line }

/// Stroke and text thickness. Absent on the wire means medium.
enum InkSize { thin, medium, thick }

InkTool inkToolOf(Object? v) => switch (v) {
  'highlighter' => InkTool.highlighter,
  'eraser' => InkTool.eraser,
  'line' => InkTool.line,
  _ => InkTool.pen,
};

InkSize inkSizeOf(Object? v) => switch (v) {
  'thin' => InkSize.thin,
  'thick' => InkSize.thick,
  _ => InkSize.medium,
};

bool _num(Object? v) => v is num;
bool _shortId(Object? v) => v is String && v.isNotEmpty && v.length <= 256;

/// Validates and normalises one whiteboard message; null for anything the web would reject.
Wire? parseWire(Object? decoded) {
  if (decoded is! Map) return null;
  final d = decoded;
  final t = d['t'];
  switch (t) {
    case 'wb_open' || 'wb_close' || 'pointer_hide' || 'wb_grant' || 'wb_revoke':
      return {'t': t};
    case 'clear':
      if (d['id'] == null) return {'t': 'clear'};
      return _shortId(d['id']) ? {'t': 'clear', 'id': d['id']} : null;
    case 'undo':
      if (d['targetId'] == null && d['targetAuthor'] == null) {
        return {'t': 'undo'};
      }
      if (!_shortId(d['targetId']) || !_shortId(d['targetAuthor'])) return null;
      return {
        't': 'undo',
        'targetId': d['targetId'],
        'targetAuthor': d['targetAuthor'],
      };
    case 'wb_present':
      final url = d['imageUrl'];
      if (!_num(d['presentationId']) ||
          !_num(d['page']) ||
          !_num(d['total']) ||
          url is! String ||
          !url.startsWith('https://')) {
        return null;
      }
      return {
        't': 'wb_present',
        'presentationId': d['presentationId'],
        'page': d['page'],
        'total': d['total'],
        'imageUrl': url,
      };
    case 'wb_board_page':
      final page = d['page'];
      final total = d['total'];
      if (page is! int ||
          total is! int ||
          page < 1 ||
          page > total ||
          total > whiteboardMaxBoardPages) {
        return null;
      }
      return {
        't': 'wb_board_page',
        'page': page,
        'total': total,
        if (d['showBlank'] == true) 'showBlank': true,
      };
    case 'stroke_start':
      if (d['id'] is! String ||
          d['color'] is! String ||
          !_num(d['x']) ||
          !_num(d['y'])) {
        return null;
      }
      final tool = inkToolOf(d['tool']).name;
      final wire = <String, dynamic>{
        't': 'stroke_start',
        'id': d['id'],
        'color': d['color'],
        'tool': tool,
        'x': d['x'],
        'y': d['y'],
      };
      if (d['size'] == 'thin' || d['size'] == 'thick') wire['size'] = d['size'];
      return wire;
    case 'stroke_point':
      final pts = d['pts'];
      if (d['id'] is! String || pts is! List) return null;
      final points = pts
          .whereType<Map>()
          .where((p) => _num(p['x']) && _num(p['y']))
          .take(200)
          .map((p) => {'x': p['x'], 'y': p['y']})
          .toList();
      if (points.isEmpty) return null;
      return {'t': 'stroke_point', 'id': d['id'], 'pts': points};
    case 'stroke_end':
      return d['id'] is String ? {'t': 'stroke_end', 'id': d['id']} : null;
    case 'text':
      final text = d['text'];
      if (d['id'] is! String ||
          text is! String ||
          d['color'] is! String ||
          !_num(d['x']) ||
          !_num(d['y'])) {
        return null;
      }
      final wire = <String, dynamic>{
        't': 'text',
        'id': d['id'],
        'text': text.length > whiteboardTextMax
            ? text.substring(0, whiteboardTextMax)
            : text,
        'color': d['color'],
        'x': d['x'],
        'y': d['y'],
      };
      if (d['size'] == 'thin' || d['size'] == 'thick') wire['size'] = d['size'];
      if (d['format'] == 'math') wire['format'] = 'math';
      if (d['replaces'] != null) {
        final r = d['replaces'];
        if (r is! Map ||
            !_shortId(r['targetId']) ||
            !_shortId(r['targetAuthor'])) {
          return null;
        }
        wire['replaces'] = {
          'targetId': r['targetId'],
          'targetAuthor': r['targetAuthor'],
        };
      }
      return wire;
    case 'pointer_move':
      if (!_num(d['x']) || !_num(d['y'])) return null;
      return {'t': 'pointer_move', 'x': d['x'], 'y': d['y']};
    default:
      return null;
  }
}

/// Ink a student may author: their own strokes, text and undo. Everything else is the teacher's.
bool isStudentInk(String t) =>
    t == 'stroke_start' ||
    t == 'stroke_point' ||
    t == 'stroke_end' ||
    t == 'text' ||
    t == 'undo';

/// Who sent a message, as the room vouches for it — never from the packet itself.
class BoardAuthor {
  const BoardAuthor(this.identity, {required this.canManage});

  final String identity;
  final bool canManage;

  Map<String, dynamic> toJson() => {
    'identity': identity,
    'canManage': canManage,
  };
}

/// The web's `whiteboardSender`: whether a message from [identity] is allowed at all, and as whom.
/// Teachers (managers) may send anything; a student may draw and undo their own ink only while
/// drawing is granted; the pointer is anyone's.
BoardAuthor? senderOf(
  Wire wire,
  String? identity,
  List<String> managers, {
  required bool studentCanDraw,
}) {
  if (identity == null || identity.isEmpty) return null;
  if (managers.contains(identity)) {
    return BoardAuthor(identity, canManage: true);
  }
  final t = wire['t'];
  if (t == 'pointer_move' || t == 'pointer_hide') {
    return BoardAuthor(identity, canManage: false);
  }
  if (!studentCanDraw) return null;
  if (t == 'stroke_start' ||
      t == 'stroke_point' ||
      t == 'stroke_end' ||
      t == 'text') {
    return BoardAuthor(identity, canManage: false);
  }
  if (t == 'undo' &&
      wire['targetId'] != null &&
      wire['targetAuthor'] == identity) {
    return BoardAuthor(identity, canManage: false);
  }
  return null;
}

/// Blank page 1 keeps the original `board` key so older ink stays on page 1; slides are
/// `{presentationId}:{page}`.
String boardPageKey({int? presentationId, int? page}) {
  if (presentationId == null) {
    return page != null && page > 1 ? 'board:$page' : 'board';
  }
  return '$presentationId:${page ?? 1}';
}
