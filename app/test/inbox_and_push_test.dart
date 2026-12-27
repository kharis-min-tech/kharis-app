import 'package:flutter_test/flutter_test.dart';

import 'package:kharis_app/core/services/notification_service.dart';
import 'package:kharis_app/features/home/data/inbox_repository.dart';

void main() {
  group('InboxItem.fromApi', () {
    test('reads the snake_case fields', () {
      final item = InboxItem.fromApi({
        'id': 'n-1',
        'title': 'Service moved',
        'body': 'We meet at 11 this Sunday.',
        'type': 'announcement',
        'is_read': false,
        'created_at': '2026-12-20T09:30:00.000Z',
      })!;
      expect(item.id, 'n-1');
      expect(item.title, 'Service moved');
      expect(item.body, 'We meet at 11 this Sunday.');
      expect(item.type, 'announcement');
      expect(item.isRead, isFalse);
      expect(item.createdAt.toUtc(), DateTime.utc(2026, 12, 20, 9, 30));
    });

    test('is_read may be 1 or true; numeric ids become text', () {
      expect(InboxItem.fromApi({'id': 7, 'is_read': 1})!.isRead, isTrue);
      expect(InboxItem.fromApi({'id': 7, 'is_read': true})!.id, '7');
    });

    test('an item without an id is skipped', () {
      expect(InboxItem.fromApi({'title': 'x'}), isNull);
      expect(InboxItem.fromApi('nope'), isNull);
    });
  });

  group('push taps', () {
    test('a notificationId opens that inbox message, whatever the type', () {
      final target = notificationTargetFor({
        'notificationId': 'n-42',
        'type': 'event',
        'eventId': 'e-1',
      });
      expect(target.location, '/notifications?id=n-42');
      expect(target.overlay, isTrue);
    });

    test('without one, the type decides as before', () {
      expect(notificationTargetFor({'type': 'sermon'}).location, '/messages');
    });
  });
}
