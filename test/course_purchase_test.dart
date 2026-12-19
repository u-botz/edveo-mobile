import 'package:edveo/features/workspace/data/workspace_repository.dart';
import 'package:edveo/features/workspace/presentation/discovery_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('courses are bought in the app; programmes still open the website', (tester) async {
    tester.view.physicalSize = const Size(800, 3000); // every card built at once
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          discoveryProvider.overrideWith(
            (ref) async => {
              'available_programmes': [
                {'id': 9, 'title': 'KEAM batch', 'join_path': '/programmes/keam'},
              ],
              'available_courses': [
                {'id': 1, 'title': 'Algebra', 'is_free': false, 'price_cents': 49900, 'price_formatted': '₹499'},
                {'id': 2, 'title': 'Intro', 'is_free': true, 'price_cents': 0, 'price_formatted': 'Free'},
              ],
            },
          ),
        ],
        child: const MaterialApp(home: DiscoveryScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Buy course'), findsOneWidget);
    expect(find.text('Join for free'), findsOneWidget);
    expect(find.text('View course'), findsOneWidget); // the programme
  });
}
