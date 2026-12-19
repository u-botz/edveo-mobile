// The 1:1 class's shared board over the room's data channel, ported from the web room's
// `useClassroomBoard` (frontend/features/live-session/hooks/use-classroom-board.ts).
//
// What it keeps in step with the web:
// - every board change is journaled and sent with its entry (`sync`), reliably;
// - after every connect it asks the room for history, and announces what it holds every 10 s;
// - who may draw comes from the join answer (managers) and the LiveKit sender, never the packet;
// - the student's drawing grant is never journaled — only the host's own device restates it on
//   connect (a fresh host revokes), so a phone never races a laptop's revoke.

import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

import 'board_ink.dart';
import 'board_journal.dart';
import 'board_painter.dart' show textBounds;
import 'board_wire.dart';

/// Sends one message on [topic]; false if it could not be sent.
typedef BoardPublish =
    Future<bool> Function(
      String topic,
      Map<String, dynamic> wire, {
      required bool reliable,
      List<String>? to,
    });

/// A slide on show: `wb_present`.
class BoardSlide {
  const BoardSlide({
    required this.presentationId,
    required this.page,
    required this.total,
    required this.imageUrl,
  });

  final int presentationId;
  final int page;
  final int total;
  final String imageUrl;
}

class BoardController extends ChangeNotifier {
  BoardController({
    required this.me,
    required List<String> managers,
    required this.canManage,
    required this.isHost,
    required this.publish,
    required this.peerCount,
    BoardJournal? journal,
    this.announceEvery = const Duration(seconds: 10),
    this.retryEvery = const Duration(seconds: 15),
  }) : managers = List.unmodifiable(managers),
       journal = journal ?? BoardJournal();

  static const _requestGap = Duration(seconds: 5);

  final String me;
  final List<String> managers;

  /// A teacher (manager) controls the board; a student draws only while granted.
  final bool canManage;

  /// The class's host device: the only one that restates the drawing grant on connect.
  final bool isHost;
  final BoardPublish publish;
  final int Function() peerCount;
  final BoardJournal journal;
  final Duration announceEvery;
  final Duration retryEvery;

  final Map<String, BoardInk> _pages = {};
  final _snapshots = BoardSnapshotReceiver();
  final Set<String> _responding = {};
  final List<Timer> _timers = [];
  bool _requesting = false;
  bool _needsRetry = false;
  DateTime _requestedAt = DateTime.fromMillisecondsSinceEpoch(0);

  bool open = false;
  ({int current, int total}) pages = (current: 1, total: 1);
  BoardSlide? slide;
  bool studentGranted = false;

  /// The other person's pointer, in board coordinates.
  Offset? pointer;

  /// Bumped on every visible change, so the painter knows to repaint.
  int revision = 0;

  // The local pen.
  InkTool tool = InkTool.pen;
  InkSize size = InkSize.medium;
  String color = boardColors.first;
  String? _strokeId;
  final List<Offset> _pending = [];
  Timer? _flush;

  /// The Text tool: a tap places or edits a text box, a drag moves one. Strokes are off meanwhile.
  bool textTool = false;

  /// A straight line being dragged: where it starts and where the finger is. Drawn as a preview
  /// only; the line is sent once, when the finger lifts (the web's line tool).
  (Offset, Offset)? linePreview;

  BoardAuthor get _self => BoardAuthor(me, canManage: canManage);

  bool get canDraw => canManage || studentGranted;

  String get pageKey => boardPageKey(
    presentationId: slide?.presentationId,
    page: slide?.page ?? pages.current,
  );

  BoardInk get ink => _inkFor(pageKey);

  BoardInk _inkFor(String key) => _pages.putIfAbsent(key, BoardInk.new);

  void _changed() {
    revision++;
    notifyListeners();
  }

  // ── Receiving ──────────────────────────────────────────────────────────────────────────────

  /// One data-channel packet from the room, with the LiveKit identity that sent it.
  void receive(String? topic, List<int> data, String? sender) {
    if (topic == whiteboardTopic) {
      _receiveBoard(data, sender);
    } else if (topic == whiteboardSyncTopic) {
      _receiveSync(data, sender);
    }
  }

  void _receiveBoard(List<int> data, String? sender) {
    if (data.length > 15000) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(data));
    } on Object {
      return;
    }
    final wire = parseWire(decoded);
    if (wire == null) return;
    final author = senderOf(
      wire,
      sender,
      managers,
      studentCanDraw: canManage && studentGranted,
    );
    if (author == null) return;
    switch (wire['t']) {
      case 'wb_grant' || 'wb_revoke':
        studentGranted = wire['t'] == 'wb_grant';
        return _changed();
      case 'pointer_move':
        pointer = Offset(
          (wire['x'] as num).toDouble(),
          (wire['y'] as num).toDouble(),
        );
        return _changed();
      case 'pointer_hide':
        pointer = null;
        return _changed();
    }
    final sync = (decoded as Map)['sync'];
    if (sync != null) return _acceptLive(wire, author, sync);
    // A client too old to send its entry: journal it on the page showing, where it is drawn.
    if (_applyView(wire)) return _changed();
    try {
      journal.adopt(wire, pageKey, author);
    } on BoardTooLarge {
      // Keep drawing live.
    }
    if (ink.apply(wire, author)) _changed();
  }

  void _acceptLive(Wire wire, BoardAuthor author, Object? sync) {
    final entry = sync is Map && sync['v'] == 1 ? parseBoardEntry(sync) : null;
    if (entry == null ||
        entry.author.identity != author.identity ||
        entry.author.canManage != author.canManage ||
        jsonEncode(entry.event) != jsonEncode(wire)) {
      return;
    }
    final bool added;
    try {
      added = journal.merge([entry]);
    } on BoardTooLarge {
      if (!_applyView(wire)) ink.apply(wire, author);
      return _changed();
    }
    if (!added) return;
    if (!_applyView(entry.event)) {
      _inkFor(entry.page).apply(entry.event, entry.author);
    }
    _changed();
    if ((journal.versions[entry.stream] ?? 0) < entry.seq) {
      unawaited(requestHistory());
    }
  }

  /// Open/close, slide, blank page. False for anything else.
  bool _applyView(Wire wire) {
    switch (wire['t']) {
      case 'wb_open' || 'wb_close':
        open = wire['t'] == 'wb_open';
        return true;
      case 'wb_present':
        slide = BoardSlide(
          presentationId: (wire['presentationId'] as num).toInt(),
          page: (wire['page'] as num).toInt(),
          total: (wire['total'] as num).toInt(),
          imageUrl: wire['imageUrl'] as String,
        );
        return true;
      case 'wb_board_page':
        if (wire['showBlank'] == true) slide = null;
        // showBlank selects the blank surface; older packets only update its page metadata.
        pages = (current: wire['page'] as int, total: wire['total'] as int);
        return true;
      default:
        return false;
    }
  }

  void _receiveSync(List<int> data, String? sender) {
    final packet = parseBoardPacket(data);
    if (packet == null || sender == null || sender.isEmpty) return;
    final fromManager = managers.contains(sender);
    // Between two devices that may not manage the board there is nothing to trust.
    if (!fromManager && !canManage) return;
    switch (packet['t']) {
      case 'request':
        unawaited(_respond(sender, packet));
        return;
      case 'versions':
        final versions = parseVersions(packet['versions']);
        if (versions != null && journal.missing(versions)) {
          unawaited(requestHistory());
        }
        return;
    }
    final entries = _snapshots.receive(packet, sender);
    if (entries == null) return;
    _needsRetry = false;
    // A teacher restoring from a student believes only the student's own ink, plus entries
    // credited to a current manager (the owner's accepted risk, 2026-10-24).
    final vouched = fromManager
        ? entries
        : entries
              .where(
                (e) => e.author.canManage
                    ? managers.contains(e.author.identity)
                    : e.author.identity == sender &&
                          isStudentInk(e.event['t'] as String),
              )
              .toList();
    try {
      if (journal.merge(vouched)) _restore();
    } on BoardTooLarge {
      // Keep the board this device already has.
    }
  }

  /// Rebuilds every page from the journal, after a snapshot brought in history.
  void _restore() {
    final history = journal.history;
    final managed = history.where((e) => e.author.canManage).toList();
    for (final entry in managed) {
      _applyView(entry.event);
    }
    _pages.clear();
    for (final e in history) {
      final t = e.event['t'];
      if (t == 'wb_open' ||
          t == 'wb_close' ||
          t == 'wb_present' ||
          t == 'wb_board_page') {
        continue;
      }
      _inkFor(e.page).apply(e.event, e.author);
    }
    for (final page in _pages.values) {
      page.finishStrokes();
    }
    _changed();
  }

  // ── History exchange ───────────────────────────────────────────────────────────────────────

  Future<void> requestHistory({bool force = false}) async {
    if (_requesting ||
        (!force && DateTime.now().difference(_requestedAt) < _requestGap)) {
      return;
    }
    // Nobody to ask yet; whoever joins is asked from participantJoined.
    if (peerCount() == 0) return;
    _needsRetry = true;
    _requesting = true;
    _requestedAt = DateTime.now();
    final request = randomId();
    _snapshots.begin(request);
    try {
      await publish(whiteboardSyncTopic, {
        'v': 1,
        't': 'request',
        'request': request,
        'versions': journal.versions,
      }, reliable: true);
    } finally {
      _requesting = false;
    }
  }

  void announce() {
    final versions = journal.versions;
    if (versions.isEmpty) return;
    unawaited(
      publish(whiteboardSyncTopic, {
        'v': 1,
        't': 'versions',
        'versions': versions,
      }, reliable: true),
    );
  }

  Future<void> _respond(String identity, Map<String, dynamic> packet) async {
    final versions = parseVersions(packet['versions']);
    final request = packet['request'];
    if (versions == null ||
        request is! String ||
        request.isEmpty ||
        request.length > 160 ||
        _responding.contains(identity)) {
      return;
    }
    _responding.add(identity);
    try {
      for (final chunk in snapshotPackets(request, journal.since(versions))) {
        if (!await publish(
          whiteboardSyncTopic,
          chunk,
          reliable: true,
          to: [identity],
        )) {
          break;
        }
      }
    } on BoardTooLarge {
      // The requester keeps its live board.
    } finally {
      _responding.remove(identity);
    }
  }

  /// After every connect and reconnect: ask for missed history, say what we hold, and — on the
  /// host's own device only — restate who may draw.
  void connected() {
    _stopTimers();
    _timers
      ..add(Timer.periodic(announceEvery, (_) => announce()))
      ..add(
        Timer.periodic(retryEvery, (_) {
          if (_needsRetry) unawaited(requestHistory());
        }),
      );
    unawaited(requestHistory(force: true));
    announce();
    if (canManage && isHost) {
      unawaited(_send({'t': studentGranted ? 'wb_grant' : 'wb_revoke'}));
    }
  }

  /// Someone joined: ask them if we still wait for history, and (as a teacher) restate the board's
  /// state as one-shot messages for clients too old to ask.
  void participantJoined() {
    if (_needsRetry) unawaited(requestHistory());
    announce();
    if (!canManage) return;
    if (open) unawaited(_send({'t': 'wb_open'}));
    if (studentGranted && isHost) unawaited(_send({'t': 'wb_grant'}));
    final s = slide;
    if (s != null) {
      unawaited(
        _send({
          't': 'wb_present',
          'presentationId': s.presentationId,
          'page': s.page,
          'total': s.total,
          'imageUrl': s.imageUrl,
        }),
      );
    }
    if (pages.total > 1 || s == null) {
      unawaited(
        _send({
          't': 'wb_board_page',
          'page': pages.current,
          'total': pages.total,
          if (s == null) 'showBlank': true,
        }),
      );
    }
  }

  // ── Sending ────────────────────────────────────────────────────────────────────────────────

  /// A bare message, not journaled: grants, the pointer, and one-shot restatements.
  Future<bool> _send(Wire wire, {bool reliable = true}) =>
      publish(whiteboardTopic, wire, reliable: reliable);

  /// Journals a board change and sends it with its entry, always reliably.
  Future<void> _publishChange(Wire wire) async {
    BoardEntry? entry;
    try {
      entry = journal.append(wire, pageKey, _self);
    } on BoardTooLarge {
      // The room still sees it live; it just cannot be replayed.
    }
    await publish(
      whiteboardTopic,
      entry == null
          ? wire
          : {
              ...wire,
              'sync': {'v': 1, ...entry.toJson()},
            },
      reliable: true,
    );
  }

  void strokeStart(Offset p) {
    if (!canDraw) return;
    _endPending();
    final id = randomId();
    final wire = <String, dynamic>{
      't': 'stroke_start',
      'id': id,
      'color': color,
      'tool': tool.name,
      'x': p.dx,
      'y': p.dy,
    };
    if (size != InkSize.medium) wire['size'] = size.name;
    if (!ink.apply(wire, _self)) return;
    _strokeId = id;
    if (tool == InkTool.line) linePreview = (p, p);
    _changed();
    unawaited(_publishChange(wire));
  }

  void strokeMove(Offset p) {
    final id = _strokeId;
    if (id == null) return;
    final line = linePreview;
    if (line != null) {
      linePreview = (line.$1, p);
      return _changed();
    }
    ink.apply({
      't': 'stroke_point',
      'id': id,
      'pts': [
        {'x': p.dx, 'y': p.dy},
      ],
    }, _self);
    _pending.add(p);
    _changed();
    if (_pending.length >= strokeBatchPoints) {
      _sendPoints();
    } else {
      _flush ??= Timer(const Duration(milliseconds: 40), _sendPoints);
    }
  }

  void strokeEnd() {
    final id = _strokeId;
    if (id == null) return;
    final line = linePreview;
    linePreview = null;
    // A line is its start and its end; a tap too short to be one leaves only its start, which
    // nobody draws (the web's MIN_LINE_LENGTH).
    if (line != null && (line.$2 - line.$1).distance >= minLineLength) {
      final end = {
        't': 'stroke_point',
        'id': id,
        'pts': [
          {'x': line.$2.dx, 'y': line.$2.dy},
        ],
      };
      ink.apply(end, _self);
      unawaited(_publishChange(end));
    }
    _sendPoints();
    _strokeId = null;
    final wire = {'t': 'stroke_end', 'id': id};
    ink.apply(wire, _self);
    _changed();
    unawaited(_publishChange(wire));
  }

  void _endPending() {
    if (_strokeId != null) strokeEnd();
  }

  void _sendPoints() {
    _flush?.cancel();
    _flush = null;
    final id = _strokeId;
    if (id == null || _pending.isEmpty) return;
    final pts = [
      for (final p in _pending) {'x': p.dx, 'y': p.dy},
    ];
    _pending.clear();
    unawaited(_publishChange({'t': 'stroke_point', 'id': id, 'pts': pts}));
  }

  void undo() {
    _endPending();
    final target = ink.undoTarget(_self);
    if (target == null) return;
    final wire = {
      't': 'undo',
      'targetId': target.$1,
      'targetAuthor': target.$2,
    };
    if (!ink.apply(wire, _self)) return;
    _changed();
    unawaited(_publishChange(wire));
  }

  bool get canUndo => ink.undoTarget(_self) != null;

  // ── Text ───────────────────────────────────────────────────────────────────────────────────

  /// The text box under [p] that this device may edit: a teacher any, a student their own.
  InkAction? textAt(Offset p) {
    for (final box in visibleTexts(ink).reversed) {
      if (!canManage && box.author.identity != me) continue;
      if (textBounds(box).inflate(6).contains(p)) return box;
    }
    return null;
  }

  /// Places a new text box at [at] in the current colour and size, or — with [editing] — changes
  /// that box's text (empty deletes it; undo brings it back). Unchanged sends nothing.
  void placeText(String value, {Offset? at, InkAction? editing}) {
    if (!canDraw) return;
    _endPending();
    // Trailing blanks only: leading spaces may be deliberate indentation.
    final text = value.replaceFirst(RegExp(r'\s+$'), '');
    if (editing != null) {
      if (text == editing.text &&
          color == editing.color &&
          size == editing.size) {
        return;
      }
      _sendText(text, editing.point, color, size, replaces: editing);
    } else if (text.trim().isNotEmpty && at != null) {
      _sendText(text, at, color, size);
    }
  }

  /// Moves a box: a new box with the same text, replacing the old one. At least a corner stays on
  /// the board so it can be grabbed again.
  void moveText(InkAction box, Offset to) {
    if (!canDraw) return;
    final clamped = Offset(
      to.dx.clamp(0, boardWidth - 20),
      to.dy.clamp(0, boardHeight - 20),
    );
    if (clamped == box.point) return;
    _sendText(box.text, clamped, box.color, box.size, replaces: box);
  }

  void _sendText(
    String text,
    Offset at,
    String color,
    InkSize size, {
    InkAction? replaces,
  }) {
    final wire = <String, dynamic>{
      't': 'text',
      'id': randomId(),
      'text': text.length > whiteboardTextMax
          ? text.substring(0, whiteboardTextMax)
          : text,
      'color': color,
      'x': at.dx,
      'y': at.dy,
    };
    if (size != InkSize.medium) wire['size'] = size.name;
    if (replaces != null) {
      wire['replaces'] = {
        'targetId': replaces.id,
        'targetAuthor': replaces.author.identity,
      };
    }
    if (replaces?.isMath == true) wire['format'] = 'math';
    if (!ink.apply(wire, _self)) return;
    _changed();
    unawaited(_publishChange(wire));
  }

  // ── Slides ─────────────────────────────────────────────────────────────────────────────────

  /// Puts a slide on the board for everyone. As on the web, it stays up until another replaces
  /// it; there is no message that takes it down.
  void present(BoardSlide s) {
    if (!canManage || !s.imageUrl.startsWith('https://')) return;
    _endPending();
    final wire = {
      't': 'wb_present',
      'presentationId': s.presentationId,
      'page': s.page,
      'total': s.total,
      'imageUrl': s.imageUrl,
    };
    _applyView(wire);
    _changed();
    unawaited(_publishChange(wire));
  }

  void clear() {
    if (!canManage) return;
    _endPending();
    final wire = {'t': 'clear', 'id': randomId()};
    if (!ink.apply(wire, _self)) return;
    _changed();
    unawaited(_publishChange(wire));
  }

  void setOpen(bool value) {
    if (!canManage || open == value) return;
    _endPending();
    final wire = {'t': value ? 'wb_open' : 'wb_close'};
    _applyView(wire);
    _changed();
    unawaited(_publishChange(wire));
  }

  void turnPage(int page) {
    if (!canManage) return;
    final next = page.clamp(1, pages.total);
    if (next == pages.current) return;
    _goToPage(next, pages.total);
  }

  void newPage() {
    if (!canManage || pages.total >= whiteboardMaxBoardPages) return;
    _goToPage(pages.total + 1, pages.total + 1);
  }

  void _goToPage(int page, int total) {
    _endPending();
    final wire = {'t': 'wb_board_page', 'page': page, 'total': total};
    _applyView(wire);
    _changed();
    unawaited(_publishChange(wire));
  }

  void setGrant(bool value) {
    if (!canManage || studentGranted == value) return;
    studentGranted = value;
    _changed();
    unawaited(_send({'t': value ? 'wb_grant' : 'wb_revoke'}));
  }

  void setTool(InkTool value) {
    tool = value;
    textTool = false;
    notifyListeners();
  }

  void setTextTool() {
    _endPending();
    textTool = true;
    notifyListeners();
  }

  void setColor(String value) {
    color = value;
    if (tool == InkTool.eraser && !textTool) tool = InkTool.pen;
    notifyListeners();
  }

  void setSize(InkSize value) {
    size = value;
    notifyListeners();
  }

  void _stopTimers() {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
  }

  @override
  void dispose() {
    _stopTimers();
    _flush?.cancel();
    super.dispose();
  }
}
