import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart' hide ConnectionState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:livekit_client/livekit_client.dart';
import '../../../core/links.dart';
import '../../../core/screen_guard.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../data/live_classes.dart';
import '../data/workspace_repository.dart';
import 'board/board_controller.dart';
import 'board/board_painter.dart';
import 'board/board_wire.dart';

String _messageId() {
  final b = List.generate(16, (_) => Random.secure().nextInt(256));
  b[6] = (b[6] & 15) | 64;
  b[8] = (b[8] & 63) | 128;
  final h = b.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

class LiveRoomScreen extends ConsumerStatefulWidget {
  const LiveRoomScreen({
    super.key,
    required this.session,
    this.creator = false,
  });
  final LiveClass session;
  final bool creator;
  @override
  ConsumerState<LiveRoomScreen> createState() => _LiveRoomScreenState();
}

class _LiveRoomScreenState extends ConsumerState<LiveRoomScreen> {
  Room? _room;
  EventsListener<RoomEvent>? _listener;
  BoardController? _board;
  LiveJoinTicket? _ticket;
  Timer? _waiting, _heartbeat;
  bool _joining = false,
      _waitingForHost = false,
      _hand = false,
      _mediaBusy = false,
      _connected = false;
  String? _error;
  final _chat = ValueNotifier<List<({String name, String text})>>([]);
  final _sent = <String>{};
  DateTime _lastBeat = DateTime.now();

  @override
  void dispose() {
    _waiting?.cancel();
    _heartbeat?.cancel();
    _board?.dispose();
    _chat.dispose();
    _room?.removeListener(_changed);
    unawaited(_listener?.dispose());
    unawaited(_room?.dispose());
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _join() async {
    if (_joining || _room != null) return;
    setState(() {
      _joining = true;
      _error = null;
    });
    Room? connectingRoom;
    EventsListener<RoomEvent>? connectingListener;
    try {
      final path = widget.creator
          ? '/api/tenant/live-sessions/${widget.session.id}/join-link'
          : '/api/mobile/student/live-sessions/${widget.session.id}/join-link';
      final raw = jsonMap(
        await ref.read(workspaceRepositoryProvider).get(path),
      );
      final ticket = LiveJoinTicket.fromJson(
        raw['data'] is Map ? jsonMap(raw['data']) : raw,
      );
      if (!mounted) return;
      if (ticket.rejected) {
        throw const FormatException(
          'The host declined your request to join. Contact your educator.',
        );
      }
      if (ticket.waiting) {
        setState(() => _waitingForHost = true);
        _waiting?.cancel();
        _waiting = Timer(const Duration(seconds: 5), _join);
        return;
      }
      if (ticket.url != null) {
        await openExternal(context, ticket.url!);
        return;
      }
      _waiting?.cancel();
      final room = connectingRoom = Room(
        roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true),
      );
      final listener = connectingListener = room.createListener();
      await room.prepareConnection(ticket.server!, ticket.token!);
      // Learners enter quietly. They explicitly turn on permitted devices once connected.
      await room.connect(ticket.server!, ticket.token!);
      if (!mounted) {
        await listener.dispose();
        await room.dispose();
        return;
      }
      _ticket = ticket;
      _board = BoardController(
        me: room.localParticipant?.identity ?? '',
        managers: ticket.managers,
        canManage: ticket.canManageBoard,
        isHost: ticket.host == room.localParticipant?.identity,
        publish: (topic, wire, {required reliable, to}) async {
          try {
            await room.localParticipant?.publishData(
              utf8.encode(jsonEncode(wire)),
              topic: topic,
              reliable: reliable,
              destinationIdentities: to,
            );
            return true;
          } catch (_) {
            return false;
          }
        },
        peerCount: () => room.remoteParticipants.length,
      )..addListener(_changed);
      listener
        ..on<DataReceivedEvent>(_receive)
        ..on<ParticipantConnectedEvent>((_) => _board?.participantJoined())
        ..on<RoomReconnectedEvent>((_) {
          _board?.connected();
          _changed();
        })
        ..on<RoomDisconnectedEvent>((_) {
          if (mounted) {
            setState(() {
              _connected = false;
              _error =
                  'You have left the class. You can join again if it is still open.';
            });
          }
          _heartbeat?.cancel();
        });
      room.addListener(_changed);
      setState(() {
        _room = room;
        _listener = listener;
        _waitingForHost = false;
        _connected = true;
      });
      _board!.connected();
      if (!widget.creator) {
        _lastBeat = DateTime.now();
        _heartbeat = Timer.periodic(
          const Duration(seconds: 30),
          (_) => _beat(),
        );
      }
    } catch (e) {
      _waiting?.cancel();
      await connectingListener?.dispose();
      await connectingRoom?.dispose();
      if (mounted) {
        setState(() {
          _waitingForHost = false;
          _error = friendlyError(e);
        });
      }
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  Future<void> _beat() async {
    final now = DateTime.now();
    final seconds = now.difference(_lastBeat).inSeconds.clamp(0, 60);
    _lastBeat = now;
    try {
      await ref.read(workspaceRepositoryProvider).post(
        '/api/mobile/student/live-sessions/${widget.session.id}/heartbeat',
        {'elapsed_seconds': seconds},
      );
    } catch (_) {
      /* A dropped heartbeat must not interrupt the class. */
    }
  }

  void _receive(DataReceivedEvent event) {
    if (event.topic == whiteboardTopic || event.topic == whiteboardSyncTopic) {
      _board?.receive(event.topic, event.data, event.participant?.identity);
      return;
    }
    try {
      final body = jsonMap(jsonDecode(utf8.decode(event.data)));
      if (event.topic == 'edveo-chat' &&
          body['t'] == 'chat' &&
          !_sent.contains(body['id'])) {
        final text = jsonText(body['text']);
        if (text.trim().isNotEmpty) {
          _chat.value = [
            ..._chat.value,
            (
              name: event.participant?.name.isNotEmpty == true
                  ? event.participant!.name
                  : jsonText(body['name'], 'Participant'),
              text: text,
            ),
          ].takeLast(200);
        }
      }
      final sender = event.participant?.identity;
      final host = _ticket?.host;
      final trusted =
          sender == null ||
          (host != null &&
              (sender == host || sender == '$host-cj' || sender == '$host-cp'));
      if (event.topic == 'edveo-session' &&
          trusted &&
          body['t'] == 'session_ended') {
        unawaited(_room?.disconnect());
      }
    } catch (_) {
      /* Ignore malformed packets from room participants. */
    }
  }

  bool _may(TrackSource source) {
    final p = _room?.localParticipant?.permissions;
    if (p == null || !p.canPublish) return false;
    final name = source == TrackSource.microphone ? 'MICROPHONE' : 'CAMERA';
    return p.canPublishSources.isEmpty ||
        p.canPublishSources.any((s) => s.name == name);
  }

  Future<void> _toggle(bool microphone) async {
    if (_mediaBusy) return;
    setState(() => _mediaBusy = true);
    try {
      final local = _room!.localParticipant!;
      if (microphone) {
        await local.setMicrophoneEnabled(!local.isMicrophoneEnabled());
      } else {
        await local.setCameraEnabled(!local.isCameraEnabled());
      }
    } catch (_) {
      if (mounted) {
        showWorkspaceError(
          context,
          const FormatException(
            'Allow camera or microphone access in your phone settings, then try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _mediaBusy = false);
    }
  }

  Future<void> _raiseHand() async {
    try {
      await ref.read(workspaceRepositoryProvider).post(
        '/api/tenant/live-sessions/${widget.session.id}/hand',
        {'raised': !_hand},
      );
      if (mounted) setState(() => _hand = !_hand);
    } catch (e) {
      if (mounted) showWorkspaceError(context, e);
    }
  }

  void _openChat() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _RoomChat(
        messages: _chat,
        send: (text) async {
          final id = _messageId();
          _sent.add(id);
          try {
            await ref.read(workspaceRepositoryProvider).post(
              '/api/tenant/live-sessions/${widget.session.id}/chat',
              {'id': id, 'text': text},
            );
          } catch (_) {
            _sent.remove(id);
            rethrow;
          }
          if (!mounted) return;
          _sent.add(id);
          _chat.value = [
            ..._chat.value,
            (name: 'You', text: text),
          ].takeLast(200);
        },
      ),
    );
  }

  VideoTrack? get _stage {
    final people = _room?.remoteParticipants.values.toList() ?? [];
    for (final p in people) {
      for (final t in p.videoTrackPublications) {
        if (t.source == TrackSource.screenShareVideo &&
            t.name != 'edveo-board-recording' &&
            t.subscribed &&
            !t.muted &&
            t.track is VideoTrack) {
          return t.track as VideoTrack;
        }
      }
    }
    people.sort(
      (a, b) => a.identity == _ticket?.host
          ? -1
          : b.identity == _ticket?.host
          ? 1
          : 0,
    );
    for (final p in people) {
      for (final t in p.videoTrackPublications) {
        if (t.source == TrackSource.camera &&
            t.subscribed &&
            !t.muted &&
            t.track is VideoTrack) {
          return t.track as VideoTrack;
        }
      }
    }
    return null;
  }

  Widget _boardStage() {
    final board = _board!;
    return FittedBox(
      fit: BoxFit.contain,
      child: SizedBox(
        width: boardWidth,
        height: boardHeight,
        child: Stack(
          children: [
            const Positioned.fill(child: ColoredBox(color: Colors.white)),
            if (board.slide != null)
              Positioned.fill(
                child: Image.network(
                  board.slide!.imageUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) =>
                      const Center(child: Text('Slide unavailable')),
                ),
              ),
            Positioned.fill(
              child: GestureDetector(
                onPanStart: board.canDraw
                    ? (e) => board.strokeStart(e.localPosition)
                    : null,
                onPanUpdate: board.canDraw
                    ? (e) => board.strokeMove(e.localPosition)
                    : null,
                onPanEnd: board.canDraw ? (_) => board.strokeEnd() : null,
                child: CustomPaint(
                  painter: BoardPainter(
                    ink: board.ink,
                    revision: board.revision,
                    pointer: board.pointer,
                    blankBackground: board.slide == null,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = _connected && _room != null;
    final stage = active ? _stage : null;
    // Not for the host: a protected window would show black if the teacher shares their screen.
    return ScreenGuard(enabled: !widget.creator, child: Scaffold(
      backgroundColor: const Color(0xFF101B31),
      appBar: AppBar(
        backgroundColor: const Color(0xFF101B31),
        foregroundColor: Colors.white,
        title: Text(widget.session.title),
      ),
      body: SafeArea(
        child: active
            ? Column(
                children: [
                  if (_room!.connectionState == ConnectionState.reconnecting)
                    const LinearProgressIndicator(),
                  Expanded(
                    child: _board?.open == true
                        ? _boardStage()
                        : stage != null
                        ? VideoTrackRenderer(stage, fit: VideoViewFit.contain)
                        : const Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.headphones_rounded,
                                  color: Colors.white70,
                                  size: 60,
                                ),
                                SizedBox(height: 16),
                                Text(
                                  'You’re in the class',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                  ),
                                ),
                                SizedBox(height: 8),
                                Text(
                                  'The stage will appear when someone shares video.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Colors.white70),
                                ),
                              ],
                            ),
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      '${_room!.remoteParticipants.length + 1} in class',
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (_may(TrackSource.microphone))
                        IconButton.filled(
                          tooltip: 'Toggle microphone',
                          onPressed: _mediaBusy ? null : () => _toggle(true),
                          icon: Icon(
                            _room!.localParticipant!.isMicrophoneEnabled()
                                ? Icons.mic
                                : Icons.mic_off,
                          ),
                        ),
                      if (_may(TrackSource.camera))
                        IconButton.filled(
                          tooltip: 'Toggle camera',
                          onPressed: _mediaBusy ? null : () => _toggle(false),
                          icon: Icon(
                            _room!.localParticipant!.isCameraEnabled()
                                ? Icons.videocam
                                : Icons.videocam_off,
                          ),
                        ),
                      IconButton.filled(
                        tooltip: 'Class chat',
                        onPressed: _openChat,
                        icon: const Icon(Icons.chat_bubble_outline),
                      ),
                      IconButton.filled(
                        tooltip: _hand ? 'Lower hand' : 'Raise hand',
                        onPressed: _raiseHand,
                        icon: Icon(
                          _hand ? Icons.back_hand : Icons.back_hand_outlined,
                        ),
                      ),
                      if (_board?.canManage == true)
                        IconButton.filled(
                          tooltip: 'Toggle whiteboard',
                          onPressed: () => _board!.setOpen(!_board!.open),
                          icon: const Icon(Icons.draw_outlined),
                        ),
                      IconButton.filled(
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xFFDC3545),
                        ),
                        tooltip: 'Leave class',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.call_end),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                ],
              )
            : Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.videocam_outlined,
                        color: Colors.white,
                        size: 64,
                      ),
                      const SizedBox(height: 24),
                      Text(
                        _waitingForHost
                            ? 'Waiting for your host'
                            : 'Ready when you are',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 26,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Your camera and microphone start off.\nYou can turn on permitted devices in the class.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70, height: 1.5),
                      ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 20),
                          child: Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Color(0xFFFFB5BD)),
                          ),
                        ),
                      const SizedBox(height: 28),
                      if (_waitingForHost || _joining)
                        const CircularProgressIndicator(color: Colors.white)
                      else
                        FilledButton.icon(
                          onPressed: _room == null
                              ? _join
                              : () async {
                                  await _listener?.dispose();
                                  await _room?.dispose();
                                  _board?.dispose();
                                  _room = null;
                                  _listener = null;
                                  _board = null;
                                  if (mounted) await _join();
                                },
                          icon: const Icon(Icons.login_rounded),
                          label: const Text('Join class'),
                        ),
                    ],
                  ),
                ),
              ),
      ),
    ));
  }
}

extension _Tail<T> on List<T> {
  List<T> takeLast(int count) =>
      length <= count ? this : sublist(length - count);
}

class _RoomChat extends StatefulWidget {
  const _RoomChat({required this.messages, required this.send});
  final ValueNotifier<List<({String name, String text})>> messages;
  final Future<void> Function(String) send;
  @override
  State<_RoomChat> createState() => _RoomChatState();
}

class _RoomChatState extends State<_RoomChat> {
  final _text = TextEditingController();
  bool _sending = false;
  String? _error;
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending || _text.text.trim().isEmpty) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.send(_text.text.trim());
      if (mounted) _text.clear();
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .55,
      child: Column(
        children: [
          const Text(
            'Class chat',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          Expanded(
            child: ValueListenableBuilder(
              valueListenable: widget.messages,
              builder: (_, rows, __) => ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final row in rows)
                    ListTile(
                      title: Text(
                        row.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                      subtitle: Text(row.text),
                    ),
                ],
              ),
            ),
          ),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.red)),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    maxLength: 2000,
                    decoration: const InputDecoration(
                      hintText: 'Write a message',
                      counterText: '',
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                IconButton(
                  tooltip: 'Send message',
                  onPressed: _sending ? null : _send,
                  icon: const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
