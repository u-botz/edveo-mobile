import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../data/workspace_repository.dart';

/// Shared pagination and error handling for the real lead, receipt, and settlement feeds.
class RecordsScreen extends ConsumerStatefulWidget {
  const RecordsScreen({
    super.key,
    required this.title,
    required this.path,
    required this.itemBuilder,
    this.emptyMessage = 'New activity will appear here.',
    this.actions = const [],
    this.intro,
  });
  final String title, path, emptyMessage;
  final Widget Function(BuildContext, Map<String, dynamic>) itemBuilder;
  final List<Widget> actions;
  final Widget? intro;
  @override
  ConsumerState<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends ConsumerState<RecordsScreen> {
  final _rows = <Map<String, dynamic>>[];
  bool _loading = true, _more = false;
  int _page = 0, _last = 1;
  Object? _error;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (!reset && (_more || _loading)) return;
    final generation = reset ? ++_generation : _generation;
    final next = reset ? 1 : _page + 1;
    setState(() {
      _error = null;
      if (reset) {
        _loading = true;
      } else {
        _more = true;
      }
    });
    try {
      final result = await ref
          .read(workspaceRepositoryProvider)
          .page(widget.path, page: next);
      if (!mounted || generation != _generation) return;
      setState(() {
        if (reset) _rows.clear();
        _rows.addAll(result.rows);
        _page = result.page;
        _last = result.lastPage;
        _loading = false;
        _more = false;
      });
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = error;
          _loading = false;
          _more = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: workspaceBackground,
    appBar: AppBar(title: Text(widget.title), actions: widget.actions),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(
            onRefresh: () => _load(reset: true),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (widget.intro != null) ...[
                  widget.intro!,
                  const SizedBox(height: 16),
                ],
                if (_error != null)
                  WorkspaceEmpty(
                    title: 'Could not load activity',
                    message: friendlyError(_error!),
                    action: 'Try again',
                    onAction: () => _load(reset: _rows.isEmpty),
                  ),
                if (_rows.isEmpty && _error == null)
                  WorkspaceEmpty(
                    title: 'Nothing here yet',
                    message: widget.emptyMessage,
                  ),
                for (final row in _rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: widget.itemBuilder(context, row),
                  ),
                if (_page < _last && _error == null)
                  Center(
                    child: TextButton(
                      onPressed: _more ? null : () => _load(),
                      child: Text(_more ? 'Loading…' : 'Load more'),
                    ),
                  ),
                const SizedBox(height: 24),
              ],
            ),
          ),
  );
}
