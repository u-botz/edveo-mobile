import 'package:edveo/core/screen_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the screen stays protected until the last guarded screen closes', (tester) async {
    final calls = <Object?>[];
    const channel = MethodChannel('edveo/screen');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

    Future<void> show(List<bool> guards) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [for (final (i, on) in guards.indexed) ScreenGuard(key: ValueKey('$i $on'), enabled: on, child: const Text('x'))],
        ),
      ),
    );

    await show([false]); // the host of a live class
    expect(calls, isEmpty);
    await show([true, true]); // "Up next" replaces one lesson with another
    await show([true]);
    expect(calls, [true]);
    await show([]);
    expect(calls, [true, false]);
  });
}
