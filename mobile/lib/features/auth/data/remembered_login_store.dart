import 'package:shared_preferences/shared_preferences.dart';

/// Stores only the user's optional email convenience preference.
///
/// Passwords and authentication tokens must never be written here. Session
/// credentials belong in the platform-backed secure session store.
class RememberedLoginStore {
  RememberedLoginStore({SharedPreferences? preferences})
      : _preferences = preferences;

  static const String preferenceKey = 'chatify_remembered_login_email';

  final SharedPreferences? _preferences;

  Future<SharedPreferences> get _store async =>
      _preferences ?? await SharedPreferences.getInstance();

  Future<String?> readEmail() async {
    try {
      final value = (await _store).getString(preferenceKey)?.trim();
      return value == null || value.isEmpty ? null : value;
    } catch (_) {
      // Remembered email is optional and must never block sign-in.
      return null;
    }
  }

  Future<void> saveEmail(String email) async {
    try {
      final value = email.trim();
      if (value.isEmpty) {
        await clear();
        return;
      }
      await (await _store).setString(preferenceKey, value);
    } catch (_) {
      // Preference failures must not block authentication.
    }
  }

  Future<void> clear() async {
    try {
      await (await _store).remove(preferenceKey);
    } catch (_) {
      // Preference failures must not block authentication.
    }
  }
}
