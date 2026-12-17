import 'package:flutter_test/flutter_test.dart';
import 'package:chatify/features/conversations/domain/conversation_helpers.dart';

void main() {
  group('conversation helpers', () {
    test('mergeMessages replaces duplicates and sorts chronologically', () {
      final merged = mergeMessages(
        [
          {'_id': 'a', 'createdAt': '2026-12-01T10:00:00Z', 'text': 'old'},
          {'_id': 'b', 'createdAt': '2026-12-01T11:00:00Z', 'text': 'second'},
        ],
        [
          {'_id': 'a', 'createdAt': '2026-12-01T10:00:00Z', 'text': 'updated'},
          {'_id': 'c', 'createdAt': '2026-12-01T12:00:00Z', 'text': 'third'},
        ],
      );

      expect(merged.map((item) => item['_id']).toList(), ['a', 'b', 'c']);
      expect(merged.first['text'], 'updated');
    });

    test('findReplyTarget accepts raw and populated reply references', () {
      final messages = [
        {'_id': 'message-1', 'text': 'original'},
      ];

      expect(findReplyTarget(messages, 'message-1')?['text'], 'original');
      expect(
          findReplyTarget(messages, {'_id': 'message-1'})?['text'], 'original');
      expect(findReplyTarget(messages, 'missing'), isNull);
    });

    test('conversationPeerName excludes the current user', () {
      final name = conversationPeerName(
        {
          'type': 'direct',
          'participants': [
            {'id': 'me', 'name': 'Current User'},
            {'id': 'peer', 'name': 'Conversation Partner'},
          ],
        },
        {'id': 'me', 'email': 'me@example.test'},
      );

      expect(name, 'Conversation Partner');
    });
  });
}
