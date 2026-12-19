import 'package:flutter_test/flutter_test.dart';
import 'package:edveo/core/auth/offline_identity.dart';
import 'package:edveo/features/onboarding/data/creator_link.dart';
import 'package:edveo/features/auth/data/models/me_model.dart';
import 'package:edveo/features/workspace/data/workspace_repository.dart';
import 'package:edveo/features/workspace/data/live_classes.dart';
import 'package:edveo/features/workspace/data/downloads.dart';
import 'package:edveo/features/workspace/data/lesson_upload.dart';
import 'package:edveo/features/workspace/presentation/product_settings_screen.dart';

void main() {
  group('Academy entry', () {
    test('opens a creator code, public product link, or invitation', () {
      expect(creatorSlugFromInput('  My-Academy  '), 'my-academy');
      expect(
        creatorSlugFromInput('https://my-academy.edveo.co/courses/photography'),
        'my-academy',
      );
      expect(
        creatorSlugFromInput('https://edveo.co/join/my-academy'),
        'my-academy',
      );
      expect(creatorSlugFromInput('edveo://join/my-academy'), 'my-academy');
    });
    test('rejects deceptive hosts, credentials, and non-web input', () {
      for (final value in [
        'https://academy.edveo.co.evil.test',
        'https://evil.test/?tenant=academy',
        'https://evil@academy.edveo.co',
        'javascript:alert(1)',
        'https://api.edveo.co',
        'https://academy.edveo.co:123',
      ]) {
        expect(creatorSlugFromInput(value), isNull, reason: value);
      }
    });
  });
  group('Money and API contracts', () {
    test('prices preserve minor units exactly', () {
      expect(parsePriceCents('199.95'), 19995);
      expect(parsePriceCents('0.01'), 1);
      expect(parsePriceCents('9.9'), 990);
      expect(parsePriceCents('0'), 0);
      for (final value in ['-1', 'NaN', '1.005', '1e3', '', '1,000']) {
        expect(parsePriceCents(value), isNull);
      }
    });
    test('keeps pagination for flat and nested responses', () {
      final flat = WorkspacePage.fromJson({
        'data': [
          {'id': 1},
        ],
        'meta': {'current_page': 2, 'last_page': 4, 'total': 61},
      });
      expect(flat.page, 2);
      expect(flat.lastPage, 4);
      expect(flat.rows.single['id'], 1);
      final nested = WorkspacePage.fromJson({
        'data': {
          'data': [
            {'id': 2},
          ],
          'current_page': 3,
          'last_page': 3,
          'total': 42,
        },
      });
      expect(nested.page, 3);
      expect(nested.total, 42);
    });
    test(
      'editing title and price preserves commercial and content settings',
      () {
        final original = {
          'edit_revision': List.filled(64, 'a').join(),
          'title': 'Original title',
          'description': 'Original description',
          'price_amount': 10000,
          'teacher_id': 9,
          'forum': true,
          'certificate': true,
          'downloadable': false,
          'watermark_enabled': true,
          'watermark_fields': ['phone'],
          'is_private': true,
          'listed_on_website': false,
          'prerequisites': [7],
          'learning_outcomes': ['Learn a skill'],
          'learning_materials': [
            {'title': 'Guide', 'file_path': 'mf:7'},
          ],
          'pricing_mode': 'standalone',
          'default_installment_plan_id': 3,
        };
        final updated = courseUpdatePayload(
          original,
          title: 'Updated title',
          description: 'Updated description',
          priceCents: 19995,
        );
        expect(updated['expected_edit_revision'], original['edit_revision']);
        expect(updated['title'], 'Updated title');
        expect(updated['price_amount'], 19995);
        for (final key in [
          'teacher_id',
          'forum',
          'certificate',
          'downloadable',
          'watermark_enabled',
          'watermark_fields',
          'is_private',
          'listed_on_website',
          'prerequisites',
          'learning_outcomes',
          'learning_materials',
          'default_installment_plan_id',
        ]) {
          expect(updated[key], original[key], reason: key);
        }
        expect(
          () => courseUpdatePayload(
            {},
            title: 'Unsafe',
            description: '',
            priceCents: 0,
          ),
          throwsFormatException,
        );
      },
    );
  });
  group('Roles and plans', () {
    MeModel user(String role, List<String> caps, List<String> modules) =>
        MeModel.fromJson({
          'id': 8,
          'email': 'test@example.test',
          'role': role,
          'capabilities': caps,
          'entitled_modules': modules,
          'tenant': {
            'id': 7,
            'name': 'Academy',
            'slug': 'academy',
            'currency': 'USD',
          },
        });
    test(
      'creator teams can enter without pretending to be standalone teachers',
      () {
        expect(user('admin', [], []).canUseCreatorWorkspace, isTrue);
        expect(
          user('content_editor', ['course.edit'], []).canUseCreatorWorkspace,
          isTrue,
        );
        expect(
          user('student', ['course.view'], []).canUseCreatorWorkspace,
          isFalse,
        );
        expect(
          user('parent', ['course.view'], []).canUseCreatorWorkspace,
          isFalse,
        );
      },
    );
    test('module restrictions and currency come from the session', () {
      final learner = user('student', [], ['module.courses']);
      expect(learner.hasModule('module.live_sessions'), isFalse);
      expect(learner.hasModule('module.courses'), isTrue);
      expect(learner.currency, 'USD');
    });
  });
  group('Live classroom access', () {
    test('waiting and rejection never produce room tokens', () {
      expect(
        LiveJoinTicket.fromJson({
          'provider': 'livekit',
          'join_status': 'waiting',
        }).waiting,
        isTrue,
      );
      expect(
        LiveJoinTicket.fromJson({
          'provider': 'livekit',
          'join_status': 'rejected',
        }).rejected,
        isTrue,
      );
    });
    test('accepts a server ticket and board permissions', () {
      final ticket = LiveJoinTicket.fromJson({
        'provider': 'livekit',
        'server_url': 'wss://rooms.example.test',
        'token': 'short-lived-token',
        'host_identity': 'u9',
        'whiteboard_manager_identities': ['u9'],
        'can_manage_whiteboard': false,
      });
      expect(ticket.managers, ['u9']);
      expect(ticket.canManageBoard, isFalse);
      expect(ticket.token, 'short-lived-token');
    });
    test('rejects insecure or malformed destinations', () {
      expect(
        () => LiveJoinTicket.fromJson({
          'provider': 'livekit',
          'server_url': 'ws://rooms.example.test',
          'token': 'token',
        }),
        throwsFormatException,
      );
      expect(
        () => LiveJoinTicket.fromJson({'join_url': 'javascript:alert(1)'}),
        throwsFormatException,
      );
      expect(
        () => LessonUpload.secureUrl('http://uploads.example.test'),
        throwsFormatException,
      );
    });
  });
  group('Offline lessons', () {
    test(
      'offline restart accepts only a recent learner in the same academy',
      () {
        final now = DateTime.utc(2026, 11, 27);
        Map<String, dynamic> snapshot({
          String role = 'student',
          int days = 1,
        }) => {
          'checked_at': now.subtract(Duration(days: days)).toIso8601String(),
          'user': {
            'id': '9',
            'role': role,
            'tenant': {'slug': 'academy'},
          },
        };
        expect(
          offlineLearnerIdentity(
            snapshot(),
            'academy',
            now,
          )?['offline_session'],
          isTrue,
        );
        expect(
          offlineLearnerIdentity(snapshot(), 'another-academy', now),
          isNull,
        );
        expect(
          offlineLearnerIdentity(snapshot(role: 'owner'), 'academy', now),
          isNull,
        );
        expect(
          offlineLearnerIdentity(snapshot(days: 8), 'academy', now),
          isNull,
        );
        expect(
          offlineLearnerIdentity(snapshot(days: -1), 'academy', now),
          isNull,
        );
      },
    );
    test('rewrites a saved HLS stream to local segments including init maps', () {
      final saved = localHlsPlaylist(
        '#EXTM3U\n#EXT-X-MAP:URI="init.mp4"\n#EXTINF:6,\nseg.ts?signature=x\n#EXT-X-ENDLIST',
        Uri.parse('https://cdn.example.test/video/index.m3u8'),
      );
      expect(saved.files.length, 2);
      expect(saved.files.first.url, 'https://cdn.example.test/video/init.mp4');
      expect(saved.playlist, contains('s1.ts'));
      expect(saved.playlist, isNot(contains('signature=x')));
    });
    test('refuses encrypted playlists', () {
      expect(
        () => localHlsPlaylist(
          '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key"\nseg.ts',
          Uri.parse('https://cdn.example.test/video/'),
        ),
        throwsA(isA<DownloadError>()),
      );
    });
  });
}
