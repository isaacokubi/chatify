part of '../../../main.dart';

class AsyncActionButton extends StatefulWidget {
  final String label;
  final FutureOr<void> Function() onPressed;
  final IconData icon;
  const AsyncActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon = Icons.check,
  });

  @override
  State<AsyncActionButton> createState() => _AsyncActionButtonState();
}

class _AsyncActionButtonState extends State<AsyncActionButton> {
  bool _busy = false;

  Future<void> _run() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onPressed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FilledButton.icon(
        onPressed: _busy ? null : _run,
        icon: _busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(widget.icon),
        label: Text(_busy ? 'Please wait…' : widget.label),
      );
}

// Shared app state. Screens listen to this object and rebuild after login, chat, contact, memory, or payment data changes.
class AppState extends ChangeNotifier {
  final Api api;
  ThemeMode themeMode = ThemeMode.dark;
  bool ready = false;
  bool authRequested = false;
  bool startRegistration = false;
  Map<String, dynamic>? user;
  String? restoreError;
  String? encryptionError;
  final Set<String> onlineUserIds = {};
  // Monotonic counter lets chat-list screens refresh summaries without polling.
  int messageEventVersion = 0;
  io.Socket? _presenceSocket;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<RemoteMessage>? _messageOpenedSubscription;
  StreamSubscription<RemoteMessage>? _foregroundMessageSubscription;
  String? _registeredPushToken;
  DateTime? _lastIncomingBellAt;

  // Use the device's notification tone for a familiar bell-like alert. A short
  // cooldown prevents Socket.IO and Firebase from sounding twice for one message.
  void _playIncomingMessageBell() {
    final now = DateTime.now();
    final last = _lastIncomingBellAt;
    if (last != null &&
        now.difference(last) < const Duration(milliseconds: 900)) {
      return;
    }
    _lastIncomingBellAt = now;
    try {
      unawaited(FlutterRingtonePlayer().playNotification());
    } catch (_) {
      // Audio is best-effort; messaging must continue if the platform has no tone.
      unawaited(SystemSound.play(SystemSoundType.alert).catchError((_) {}));
    }
  }

  AppState({Api? api, bool autoInit = true}) : api = api ?? Api() {
    if (autoInit) init();
  }

  // Update the signed-in account and notify listeners from inside ChangeNotifier.
  void updateCurrentUser(Map<String, dynamic> updatedUser) {
    user = updatedUser;
    notifyListeners();
  }

  void clearEncryptionError() {
    encryptionError = null;
    notifyListeners();
  }

  Future<void> init() async {
    ready = false;
    restoreError = null;
    // Session restoration and local theme preferences are independent I/O.
    // Run them together so one slow storage plugin does not delay the other.
    await Future.wait<void>([
      () async {
        try {
          await api.restore().timeout(const Duration(seconds: 5));
        } catch (error) {
          // A storage plugin failure must not leave the app stuck on its splash.
          restoreError =
              'Could not restore the saved session: ${friendlyErrorMessage(error)}';
        }
      }(),
      () async {
        try {
          final preferences = await SharedPreferences.getInstance()
              .timeout(const Duration(seconds: 3));
          themeMode = preferences.getBool('chatify_dark_mode') == false
              ? ThemeMode.light
              : ThemeMode.dark;
        } catch (error) {
          restoreError ??=
              'Could not load local preferences: ${friendlyErrorMessage(error)}';
        }
      }(),
    ]);
    if (api.token != null) {
      try {
        user = Map<String, dynamic>.from((await api
            .call('GET', '/api/auth/me')
            .timeout(const Duration(seconds: 8)))['user']);
      } catch (error) {
        if (error is ApiException && error.statusCode == 401) {
          // Only a confirmed authentication rejection invalidates the saved token.
          await logout();
        } else {
          // The 8-second startup guard can expire before Api's longer offline
          // fallback runs. Read the last account-scoped /me response directly,
          // keep the token, and let cached screens open without internet.
          Map<String, dynamic>? cachedMe;
          try {
            cachedMe = await api
                .readCachedResponse('/api/auth/me')
                .timeout(const Duration(seconds: 2));
          } catch (_) {
            cachedMe = null;
          }
          final cachedUser = cachedMe?['user'];
          if (cachedUser is Map) {
            user = Map<String, dynamic>.from(cachedUser);
            api.offlineDataMode = true;
            restoreError = null;
          } else if (error is TimeoutException ||
              (error is ApiException && error.statusCode == 408)) {
            // Don't display a raw timeout exception or discard credentials.
            api.offlineDataMode = true;
            restoreError = null;
          } else {
            restoreError = friendlyErrorMessage(error);
          }
        }
      }
    }
    // Show the app as soon as the session is restored. Key provisioning and
    // push registration are independent background tasks and must not hold the
    // first frame hostage on slow networks or a cold API instance.
    if (user != null) {
      _connectPresence();
      unawaited(_finishBackgroundStartup());
    }
    ready = true;
    notifyListeners();
  }

  Future<void> _finishBackgroundStartup() async {
    try {
      await ensureEncryptionKey().timeout(const Duration(seconds: 12));
    } catch (error) {
      encryptionError = friendlyErrorMessage(error);
      notifyListeners();
    }
    try {
      await _initializePushNotifications().timeout(const Duration(seconds: 8));
    } catch (_) {
      // Push is best-effort; it must not block opening the app.
    }
  }

  /// Creates the device-local key on first use and registers only its public half.
  Future<String> ensureEncryptionKey() async {
    final accountId = user?['id']?.toString() ?? '';
    if (accountId.isEmpty)
      throw StateError('Sign in before enabling encryption.');
    final registered = user?['encryptionPublicKey']?.toString();
    final publicKey = await ChatifyE2EE.instance.publicKeyFor(
      accountId,
      registeredPublicKey:
          (registered == null || registered.isEmpty) ? null : registered,
    );
    if (registered == null || registered.isEmpty) {
      await api.call(
          'PUT', '/api/users/me/encryption-key', {'publicKey': publicKey});
      user!['encryptionPublicKey'] = publicKey;
      encryptionError = null;
      notifyListeners();
    }
    return publicKey;
  }

  /// Starts a new encryption identity after the previous device and recovery
  /// material are unavailable. Historical ciphertext remains tied to the old key.
  Future<String> resetEncryptionForThisDevice() async {
    final accountId = user?['id']?.toString() ?? '';
    if (accountId.isEmpty)
      throw StateError('Sign in before resetting encryption.');
    final publicKey = await ChatifyE2EE.instance.replaceWithFreshKey(
      accountId,
      registerPublicKey: (key) async {
        await api.call('PUT', '/api/users/me/encryption-key', {
          'publicKey': key,
          'replaceExisting': true,
        });
      },
    );
    user!['encryptionPublicKey'] = publicKey;
    encryptionError = null;
    notifyListeners();
    return publicKey;
  }

  /// Rebuilds the presence connection after credentials rotate.
  void refreshRealtimeAuthentication() {
    _connectPresence();
    // Notify active conversation widgets so their sockets can rotate the same token.
    notifyListeners();
  }

  void _connectPresence() {
    final token = api.token;
    if (token == null || token.isEmpty) return;
    _presenceSocket?.dispose();
    onlineUserIds.clear();
    _presenceSocket = io.io(
      api.base,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .setAuth({'token': token})
          .disableAutoConnect()
          .enableReconnection()
          .build(),
    );
    // Refresh the chat list after the socket reconnects so messages sent while
    // this device was offline are reflected in conversation previews.
    _presenceSocket!.onConnect((_) {
      messageEventVersion++;
      notifyListeners();
    });
    // Play one alert for incoming messages even when the user is viewing another tab.
    // The active chat screen deliberately does not play a second copy of this sound.
    _presenceSocket!.on('message:new', (data) {
      if (data is! Map) return;
      final senderId = data['senderId']?.toString();
      final currentId = user?['id']?.toString();
      messageEventVersion++;
      notifyListeners();
      if (senderId != null && senderId.isNotEmpty && senderId != currentId) {
        // Bell alert for incoming messages, never for messages sent by this user.
        _playIncomingMessageBell();
      }
    });
    _presenceSocket!.on('presence:initial', (data) {
      if (data is! Map || data['userIds'] is! List) return;
      onlineUserIds
        ..clear()
        ..addAll((data['userIds'] as List).map((id) => id.toString()));
      notifyListeners();
    });
    _presenceSocket!.on('user:online', (data) {
      if (data is Map &&
          data['userId'] != null &&
          onlineUserIds.add(data['userId'].toString())) {
        notifyListeners();
      }
    });
    _presenceSocket!.on('user:offline', (data) {
      if (data is Map &&
          data['userId'] != null &&
          onlineUserIds.remove(data['userId'].toString())) {
        notifyListeners();
      }
    });
    _presenceSocket!.onDisconnect((_) {
      if (onlineUserIds.isNotEmpty) {
        onlineUserIds.clear();
        notifyListeners();
      }
    });
    _presenceSocket!.connect();
  }

  Future<void> _initializePushNotifications() async {
    // Firebase is optional in development. Missing native Firebase configuration
    // must never prevent the user from signing in or using chat.
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) await _registerPushToken(token);
      await _tokenRefreshSubscription?.cancel();
      _tokenRefreshSubscription = messaging.onTokenRefresh.listen((token) {
        unawaited(_registerPushToken(token));
      }, onError: (_) {});
      await _messageOpenedSubscription?.cancel();
      _messageOpenedSubscription = FirebaseMessaging.onMessageOpenedApp
          .listen(_openConversationFromNotification);
      await _foregroundMessageSubscription?.cancel();
      _foregroundMessageSubscription = FirebaseMessaging.onMessage.listen((_) {
        _playIncomingMessageBell();
        chatifyScaffoldMessengerKey.currentState?.showSnackBar(
          const SnackBar(content: Text('You received a new message.')),
        );
      });
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        await _openConversationFromNotification(initialMessage);
      }
    } catch (_) {
      // No Firebase project or denied platform capability: chat remains usable.
    }
  }

  Future<void> _registerPushToken(String token) async {
    if (api.token == null || token.isEmpty) return;
    try {
      final previousToken = _registeredPushToken;
      await api.call('POST', '/api/devices', {'token': token});
      _registeredPushToken = token;
      if (previousToken != null && previousToken != token) {
        try {
          await api.call('DELETE', '/api/devices', {'token': previousToken});
        } catch (_) {
          // The newly registered token remains usable if stale-token cleanup fails.
        }
      }
    } catch (_) {
      // Registration is best-effort; a later token refresh or sign-in retries it.
    }
  }

  Future<void> _openConversationFromNotification(RemoteMessage message) async {
    final conversationId = message.data['conversationId']?.toString();
    if (conversationId == null || conversationId.isEmpty || api.token == null) {
      return;
    }
    try {
      final response = await api.call('GET', '/api/conversations');
      final conversations =
          List<dynamic>.from(response['conversations'] ?? const []);
      final matching = conversations.whereType<Map>().firstWhere(
            (item) => item['_id']?.toString() == conversationId,
            orElse: () => <String, dynamic>{},
          );
      if (matching.isEmpty) return;
      final navigator = chatifyNavigatorKey.currentState;
      if (navigator == null) return;
      navigator.push(MaterialPageRoute<void>(
        builder: (_) => Chat(
          conversation: Map<String, dynamic>.from(matching),
        ),
      ));
    } catch (_) {
      // The server remains authoritative for conversation membership.
    }
  }

  Future<String?> auth(
      bool reg, String name, String email, String pass, String phone) async {
    try {
      final d = await api.call(
          'POST',
          reg ? '/api/auth/register' : '/api/auth/login',
          reg
              ? {
                  'name': name,
                  'email': email,
                  'password': pass,
                  'phone': normalizeKenyanPhone(phone)
                }
              : {'email': email, 'password': pass});
      if (reg && d['verificationRequired'] == true) {
        return d['message']?.toString() ??
            'Check your email and confirm your address before signing in.';
      }
      await api.saveToken(d['token'].toString());
      user = Map<String, dynamic>.from(d['user']);
      // Authentication should complete as soon as the server accepts the login.
      // Encryption-key provisioning and push registration are independent setup
      // tasks; running them in the background avoids holding the user on the form.
      _connectPresence();
      notifyListeners();
      unawaited(_finishBackgroundStartup());
      return null;
    } catch (e) {
      return friendlyErrorMessage(e,
          fallback: 'Sign in failed. Check your details and try again.');
    }
  }

  Future<void> setDarkMode(bool enabled) async {
    themeMode = enabled ? ThemeMode.dark : ThemeMode.light;
    await (await SharedPreferences.getInstance())
        .setBool('chatify_dark_mode', enabled);
    notifyListeners();
  }

  void openAuth({bool register = false}) {
    authRequested = true;
    startRegistration = register;
    notifyListeners();
  }

  void returnToWelcome() {
    authRequested = false;
    startRegistration = false;
    notifyListeners();
  }

  Future<void> logout() async {
    final registeredToken = _registeredPushToken;
    if (registeredToken != null && api.token != null) {
      try {
        await api.call('DELETE', '/api/devices', {'token': registeredToken});
      } catch (_) {
        // Local sign-out must still complete when the API is unavailable.
      }
    }
    if (api.token != null) {
      try {
        await api.call(
            'POST', '/api/auth/logout', {}).timeout(const Duration(seconds: 2));
      } catch (_) {
        // Local sign-out must still complete when the API is unavailable.
      }
    }
    _registeredPushToken = null;
    _presenceSocket?.dispose();
    _presenceSocket = null;
    onlineUserIds.clear();
    await _tokenRefreshSubscription?.cancel();
    _tokenRefreshSubscription = null;
    await _messageOpenedSubscription?.cancel();
    _messageOpenedSubscription = null;
    await _foregroundMessageSubscription?.cancel();
    _foregroundMessageSubscription = null;
    await api.clearToken();
    user = null;
    authRequested = false;
    startRegistration = false;
    restoreError = null;
    notifyListeners();
  }
}

final GlobalKey<NavigatorState> chatifyNavigatorKey =
    GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> chatifyScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();
