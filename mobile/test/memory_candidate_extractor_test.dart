import 'package:flutter_test/flutter_test.dart';
import 'package:chatify/features/memories/domain/memory_candidate_extractor.dart';

void main() {
  group('memory candidate extraction', () {
    test('suggests event and task candidates locally', () {
      final candidates = extractMemoryCandidatesLocally(
        'Remember to call the doctor tomorrow at 9 AM',
      );

      expect(candidates.map((item) => item['type']), contains('EVENT'));
      expect(candidates.map((item) => item['type']), contains('TASK'));
    });

    test('parses tomorrow relative to the supplied reference date', () {
      expect(
        memoryDateFromText('tomorrow', now: DateTime(2026, 12, 17)),
        DateTime(2026, 12, 18),
      );
    });

    test('rejects impossible calendar dates', () {
      expect(memoryDateFromText('31 February 2026'), isNull);
    });
  });
}
