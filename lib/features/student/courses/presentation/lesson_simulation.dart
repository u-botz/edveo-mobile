import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// A simulation lesson is complete once it has been open this long (SIMULATIONS_PLAN.md).
const simulationCompleteAfter = Duration(seconds: 30);

/// An interactive simulation from Edveo, shown inside the lesson. Ported from edufill-app's
/// lesson_simulation.dart: change both together.
///
/// The page is the web app's own static file. It may not navigate anywhere else: a link out of
/// `/simulations/` is refused, so the web view never becomes a browser inside the app.
/// [onOpenedLongEnough] runs once, after [simulationCompleteAfter].
class LessonSimulation extends StatefulWidget {
  const LessonSimulation({super.key, required this.url, required this.title, required this.onOpenedLongEnough});

  /// Null when Edveo has archived the simulation.
  final String? url;
  final String title;
  final VoidCallback onOpenedLongEnough;

  @override
  State<LessonSimulation> createState() => _LessonSimulationState();
}

class _LessonSimulationState extends State<LessonSimulation> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // shortcut: counts time on the screen, not time looked at; same rule as the website.
    if (widget.url != null) _timer = Timer(simulationCompleteAfter, widget.onOpenedLongEnough);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.url;
    if (url == null) {
      return Container(
        constraints: const BoxConstraints(minHeight: 180),
        color: const Color(0xFF14532D),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: const Text(
          'This simulation is no longer available.',
          style: TextStyle(color: Colors.white, fontSize: 13),
          textAlign: TextAlign.center,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: MediaQuery.sizeOf(context).height * 0.62, child: SimulationWebView(url: url)),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (_) => Scaffold(
                  appBar: AppBar(title: Text(widget.title)),
                  body: SafeArea(child: SimulationWebView(url: url)),
                ),
              ),
            ),
            icon: const Icon(Icons.fullscreen_rounded),
            label: const Text('Full screen'),
          ),
        ),
      ],
    );
  }
}

class SimulationWebView extends StatelessWidget {
  const SimulationWebView({super.key, required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final home = Uri.parse(url);
    return InAppWebView(
      // The lesson screen scrolls; without this it takes the drags meant for the simulation's sliders.
      gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
      initialUrlRequest: URLRequest(url: WebUri(url)),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        useShouldOverrideUrlLoading: true,
        supportZoom: false,
        transparentBackground: true,
      ),
      shouldOverrideUrlLoading: (controller, action) async {
        final next = action.request.url;
        final allowed = next != null &&
            next.scheme == home.scheme &&
            next.host == home.host &&
            next.port == home.port &&
            next.path.startsWith('/simulations/');
        return allowed ? NavigationActionPolicy.ALLOW : NavigationActionPolicy.CANCEL;
      },
    );
  }
}
