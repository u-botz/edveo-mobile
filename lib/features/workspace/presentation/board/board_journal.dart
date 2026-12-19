// The board's history and its exchange between devices, ported from the web room's
// `WhiteboardJournal`, `snapshotPackets` and `BoardSnapshotReceiver`
// (frontend/features/live-session/lib/whiteboard-sync.ts).
//
// Every board change is an entry {stream, seq, clock, page, author, event}: a device's stream is
// its own counter, so "versions" (highest contiguous seq per stream) say exactly what a device
// holds. A device that joins late or reconnects asks for what it is missing and gets it back in
// small snapshot packets.

import 'dart:convert';
import 'dart:math';

import 'board_wire.dart';

const _maxBytes = 16 * 1024 * 1024;
const _maxEntries = 100000;

typedef BoardVersions = Map<String, int>;

class BoardEntry {
  const BoardEntry({
    required this.stream,
    required this.seq,
    required this.clock,
    required this.page,
    required this.author,
    required this.event,
  });

  final String stream;
  final int seq;
  final int clock;
  final String page;
  final BoardAuthor author;
  final Wire event;

  String get key => '$stream/$seq';

  Map<String, dynamic> toJson() => {
    'stream': stream,
    'seq': seq,
    'clock': clock,
    'page': page,
    'author': author.toJson(),
    'event': event,
  };
}

bool _positive(Object? n) => n is int && n > 0;
bool _shortString(Object? s) => s is String && s.isNotEmpty && s.length <= 160;

BoardEntry? parseBoardEntry(Object? value) {
  if (value is! Map) return null;
  final author = value['author'];
  if (!_shortString(value['stream']) ||
      !_positive(value['seq']) ||
      !_positive(value['clock']) ||
      !_shortString(value['page']) ||
      author is! Map ||
      !_shortString(author['identity']) ||
      author['canManage'] is! bool) {
    return null;
  }
  final event = parseWire(value['event']);
  final t = event?['t'];
  if (event == null ||
      t == 'pointer_move' ||
      t == 'pointer_hide' ||
      t == 'wb_grant' ||
      t == 'wb_revoke') {
    return null;
  }
  return BoardEntry(
    stream: value['stream'] as String,
    seq: value['seq'] as int,
    clock: value['clock'] as int,
    page: value['page'] as String,
    author: BoardAuthor(
      author['identity'] as String,
      canManage: author['canManage'] as bool,
    ),
    event: event,
  );
}

int _compare(BoardEntry a, BoardEntry b) {
  final byClock = a.clock.compareTo(b.clock);
  if (byClock != 0) return byClock;
  final byStream = a.stream.compareTo(b.stream);
  return byStream != 0 ? byStream : a.seq.compareTo(b.seq);
}

int _bytes(Object value) => utf8.encode(jsonEncode(value)).length;

String randomId() {
  final r = Random.secure();
  String hex(int n) =>
      List.generate(n, (_) => r.nextInt(16).toRadixString(16)).join();
  return '${hex(8)}-${hex(4)}-4${hex(3)}-${(8 + r.nextInt(4)).toRadixString(16)}${hex(3)}-${hex(12)}';
}

class BoardTooLarge implements Exception {
  const BoardTooLarge();
}

class BoardJournal {
  BoardJournal({String? stream}) : stream = stream ?? randomId();

  final String stream;
  int _sequence = 0;
  int _clock = 0;
  int _bytesHeld = 0;
  BoardEntry? _tail;
  final Map<String, BoardEntry> _entries = {};
  final BoardVersions _contiguous = {};

  List<BoardEntry> get history => _entries.values.toList()..sort(_compare);

  BoardVersions get versions => Map.of(_contiguous);

  bool isAfter(BoardEntry entry) =>
      _tail == null || _compare(entry, _tail!) > 0;

  /// Whether a peer holds anything this journal does not.
  bool missing(BoardVersions theirs) =>
      theirs.entries.any((e) => e.value > (_contiguous[e.key] ?? 0));

  /// Journals a change this device makes.
  BoardEntry append(Wire event, String page, BoardAuthor author) {
    final entry = BoardEntry(
      stream: stream,
      seq: _sequence + 1,
      clock: _clock + 1,
      page: page,
      author: author,
      event: event,
    );
    merge([entry]);
    _sequence++;
    return entry;
  }

  /// Journals a packet from a client too old to send its own entry, under a stream of ours per
  /// sender, so a later replay keeps ink this device already shows.
  BoardEntry adopt(Wire event, String page, BoardAuthor author) {
    final raw = '$stream:${author.identity}';
    final s = raw.length > 160 ? raw.substring(0, 160) : raw;
    final entry = BoardEntry(
      stream: s,
      seq: (_contiguous[s] ?? 0) + 1,
      clock: _clock + 1,
      page: page,
      author: author,
      event: event,
    );
    merge([entry]);
    return entry;
  }

  /// Adds what is new; true if anything was. Throws [BoardTooLarge] past the caps.
  bool merge(List<BoardEntry> incoming) {
    final added = <String, BoardEntry>{};
    for (final e in incoming) {
      if (!_entries.containsKey(e.key)) added[e.key] = e;
    }
    final bytes = added.values.fold<int>(
      0,
      (sum, e) => sum + _bytes(e.toJson()),
    );
    if (_bytesHeld + bytes > _maxBytes ||
        _entries.length + added.length > _maxEntries) {
      throw const BoardTooLarge();
    }
    for (final e in added.values) {
      _entries[e.key] = e;
      _clock = max(_clock, e.clock);
      if (isAfter(e)) _tail = e;
    }
    for (final s in {for (final e in added.values) e.stream}) {
      var seq = _contiguous[s] ?? 0;
      while (_entries.containsKey('$s/${seq + 1}')) {
        seq++;
      }
      _contiguous[s] = seq;
    }
    _bytesHeld += bytes;
    return added.isNotEmpty;
  }

  List<BoardEntry> since(BoardVersions theirs) =>
      history.where((e) => e.seq > (theirs[e.stream] ?? 0)).toList();
}

/// A WHITEBOARD_SYNC_TOPIC packet: `{v: 1, t: request|versions|snapshot, ...}`.
Map<String, dynamic>? parseBoardPacket(List<int> payload) {
  if (payload.length > 15000) return null;
  try {
    final value = jsonDecode(utf8.decode(payload));
    return value is Map<String, dynamic> && value['v'] == 1 ? value : null;
  } on Object {
    return null;
  }
}

BoardVersions? parseVersions(Object? value) {
  if (value is! Map) return null;
  if (value.length > 128) return null;
  final out = <String, int>{};
  for (final e in value.entries) {
    final seq = e.value;
    if (!_shortString(e.key) || seq is! int || seq < 0) return null;
    out[e.key as String] = seq;
  }
  return out;
}

/// History in reliable packets under LiveKit's 15 KiB limit (entries grouped up to 10 KB).
List<Map<String, dynamic>> snapshotPackets(
  String request,
  List<BoardEntry> entries,
) {
  final chunks = <List<Map<String, dynamic>>>[[]];
  var bytes = 0;
  for (final e in entries) {
    final json = e.toJson();
    final size = _bytes(json) + 1;
    if (size > 10000) throw const BoardTooLarge();
    if (bytes + size > 10000) {
      chunks.add([]);
      bytes = 0;
    }
    chunks.last.add(json);
    bytes += size;
  }
  final snapshot = randomId();
  return [
    for (final (i, chunk) in chunks.indexed)
      {
        'v': 1,
        't': 'snapshot',
        'request': request,
        'snapshot': snapshot,
        'index': i,
        'total': chunks.length,
        'entries': chunk,
      },
  ];
}

/// Assembles one snapshot atomically: a partial or stale one never replaces newer ink.
class BoardSnapshotReceiver {
  final Map<String, ({int total, Map<int, List<BoardEntry>> parts})> _pending =
      {};
  String? request;

  void begin(String r) {
    request = r;
    _pending.clear();
  }

  List<BoardEntry>? receive(Map<String, dynamic> packet, String sender) {
    final total = packet['total'];
    final index = packet['index'];
    final raw = packet['entries'];
    if (packet['t'] != 'snapshot' ||
        request == null ||
        request!.isEmpty ||
        packet['request'] != request ||
        !_shortString(packet['snapshot']) ||
        !_positive(total) ||
        (total as int) > 2048 ||
        index is! int ||
        index < 0 ||
        index >= total ||
        raw is! List) {
      return null;
    }
    final key = '$sender/${packet['snapshot']}';
    if (!_pending.containsKey(key) && _pending.length >= 4) return null;
    final state =
        _pending[key] ?? (total: total, parts: <int, List<BoardEntry>>{});
    if (state.total != total || state.parts.containsKey(index)) return null;
    final entries = raw.map(parseBoardEntry).toList();
    if (entries.any((e) => e == null)) return null;
    state.parts[index] = entries.cast<BoardEntry>();
    _pending[key] = state;
    if (state.parts.length != state.total) return null;
    _pending.remove(key);
    final ordered = state.parts.keys.toList()..sort();
    return [for (final i in ordered) ...state.parts[i]!];
  }
}
