import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart' show studentDioProvider;
import 'package:edveo/features/workspace/data/workspace_repository.dart';
import 'package:edveo/features/workspace/presentation/community_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a photo is sent as a file and can stand in for the text', () async {
    final folder = Directory.systemTemp.createTempSync();
    addTearDown(() => folder.deleteSync(recursive: true));
    final photo = File('${folder.path}/q.jpg')..writeAsBytesSync([1, 2, 3]);

    final form = await forumPost(title: 'Q12', body: '', photoPath: photo.path);
    expect(Map.fromEntries(form.fields), {'title': 'Q12', 'description': 'See the photo.'});
    expect(form.files.single.key, 'image');

    final reply = await forumPost(body: 'Use energy conservation.');
    expect(Map.fromEntries(reply.fields), {'description': 'Use energy conservation.'});
    expect(reply.files, isEmpty);
  });

  testWidgets('the list shows what is waiting and a doubt can be posted', (tester) async {
    final sent = <FormData>[];
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, handler) {
            if (o.method == 'POST') sent.add(o.data as FormData);
            final data = [
              {'id': 1, 'title': 'Optics doubt', 'description': 'Why?', 'imageUrl': null, 'answerCount': 0},
              {'id': 2, 'title': 'Mole doubt', 'description': 'How?', 'imageUrl': 'x', 'answerCount': 2},
            ];
            handler.resolve(Response(requestOptions: o, statusCode: 200, data: jsonDecode(jsonEncode({'data': data}))));
          },
        ),
      );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          studentDioProvider.overrideWithValue(dio),
          workspaceRepositoryProvider.overrideWithValue(WorkspaceRepository(dio)),
        ],
        child: const MaterialApp(home: CourseCommunityScreen(courseId: 7, title: 'NEET Physics')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Waiting for a reply'), findsOneWidget);
    expect(find.text('2 replies'), findsOneWidget);

    await tester.tap(find.text('Ask a doubt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Post'));
    await tester.pump();
    expect(find.text('Write your message or add a photo.'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'Q12');
    await tester.enterText(find.byType(TextFormField).last, 'How is this solved?');
    await tester.tap(find.text('Post'));
    await tester.pumpAndSettle();
    expect(Map.fromEntries(sent.single.fields), {'title': 'Q12', 'description': 'How is this solved?'});
  });
}
