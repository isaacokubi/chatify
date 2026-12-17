import 'package:flutter_test/flutter_test.dart';
import 'package:chatify/core/network/api.dart';

void main() {
  group('normalizeKenyanPhone', () {
    test('normalizes local mobile numbers', () {
      expect(normalizeKenyanPhone('0712345678'), '254712345678');
      expect(normalizeKenyanPhone('0112345678'), '254112345678');
    });

    test('normalizes international mobile numbers', () {
      expect(normalizeKenyanPhone('+254712345678'), '254712345678');
      expect(normalizeKenyanPhone('254112345678'), '254112345678');
    });

    test('rejects malformed numbers', () {
      expect(normalizeKenyanPhone('12345'), isNull);
      expect(normalizeKenyanPhone('254812345678'), isNull);
      expect(normalizeKenyanPhone('071234567'), isNull);
    });
  });
}
