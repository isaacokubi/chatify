import 'package:flutter_test/flutter_test.dart';
import 'package:chatify/features/payments/domain/payment_helpers.dart';

void main() {
  group('mergePayment', () {
    test('inserts a new payment at the beginning', () {
      final result = mergePayment(
        [
          {'paymentId': 'old'}
        ],
        {'paymentId': 'new', 'status': 'PENDING'},
      );

      expect(result.map((item) => item['paymentId']).toList(), ['new', 'old']);
    });

    test('replaces an existing payment without duplicating it', () {
      final result = mergePayment(
        [
          {'paymentId': 'same', 'status': 'PENDING'},
        ],
        {'paymentId': 'same', 'status': 'SUCCESS'},
      );

      expect(result, hasLength(1));
      expect(result.single['status'], 'SUCCESS');
    });
  });
}
