import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:chatify/features/auth/data/remembered_login_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RememberedLoginStore', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('returns null when no email has been remembered', () async {
      final store = RememberedLoginStore();

      expect(await store.readEmail(), isNull);
    });

    test('stores and reads a trimmed email address', () async {
      final store = RememberedLoginStore();

      await store.saveEmail('  alice@example.test  ');

      expect(await store.readEmail(), 'alice@example.test');
    });

    test('clears a previously remembered email', () async {
      final store = RememberedLoginStore();
      await store.saveEmail('alice@example.test');

      await store.clear();

      expect(await store.readEmail(), isNull);
    });

    test('empty email clears the remembered value', () async {
      final store = RememberedLoginStore();
      await store.saveEmail('alice@example.test');

      await store.saveEmail('   ');

      expect(await store.readEmail(), isNull);
    });

    test('persists only the email preference key', () async {
      final store = RememberedLoginStore();
      await store.saveEmail('alice@example.test');

      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getKeys(), {RememberedLoginStore.preferenceKey});
      expect(preferences.getString(RememberedLoginStore.preferenceKey),
          'alice@example.test');
    });
  });
}
