import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:chatify/main.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _FakeVideoPlayerPlatform extends VideoPlayerPlatform {
  int _nextId = 1;
  int playCalls = 0;
  int pauseCalls = 0;
  int disposeCalls = 0;
  final Set<int> _playingPlayers = {};
  final Map<int, StreamController<VideoEvent>> _events = {};
  final List<String> requestedUris = [];

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = _nextId++;
    requestedUris.add(options.dataSource.uri ?? '');
    late final StreamController<VideoEvent> controller;
    controller = StreamController<VideoEvent>.broadcast(
      onListen: () {
        scheduleMicrotask(() {
          if (!controller.isClosed) {
            controller.add(VideoEvent(
              eventType: VideoEventType.initialized,
              duration: const Duration(seconds: 20),
              size: const Size(640, 360),
            ));
          }
        });
      },
    );
    _events[id] = controller;
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;

  @override
  Future<void> play(int playerId) async {
    playCalls++;
    _playingPlayers.add(playerId);
    _events[playerId]?.add(VideoEvent(
      eventType: VideoEventType.isPlayingStateUpdate,
      isPlaying: true,
    ));
  }

  @override
  Future<void> pause(int playerId) async {
    // video_player sends an initial pause while applying the controller's
    // default isPlaying=false state. Count only an actual playing-to-paused
    // transition so this tracks the viewer's user action.
    if (_playingPlayers.remove(playerId)) pauseCalls++;
    _events[playerId]?.add(VideoEvent(
      eventType: VideoEventType.isPlayingStateUpdate,
      isPlaying: false,
    ));
  }

  @override
  Future<void> dispose(int playerId) async {
    disposeCalls++;
    _playingPlayers.remove(playerId);
    await _events.remove(playerId)?.close();
  }

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> seekTo(int playerId, Duration position) async {}

  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;

  @override
  Widget buildView(int playerId) =>
      SizedBox(key: ValueKey('fake-video-$playerId'));
}

void main() {
  test('home navigation is restricted to the signed-in role', () {
    expect(
      homeDestinationKeysForRole('admin'),
      ['chats', 'contacts', 'profile', 'admin'],
    );
    expect(
      homeDestinationKeysForRole('user'),
      ['chats', 'contacts', 'profile'],
    );
    expect(
      homeDestinationKeysForRole('user', includeBusiness: true),
      ['chats', 'business', 'contacts', 'profile'],
    );
    expect(
      homeDestinationKeysForRole('user', includeSchool: true),
      ['chats', 'contacts', 'profile', 'school'],
    );
    expect(
      homeDestinationKeysForRole(
        'user',
        includeBusiness: true,
        includeSchool: true,
      ),
      ['chats', 'business', 'contacts', 'profile', 'school'],
    );
    expect(
      homeDestinationKeysForRole(null),
      ['chats', 'contacts', 'profile'],
    );
  });

  testWidgets('administrator home hides business and school modules',
      (tester) async {
    // Home includes the platform admin dashboard; give it a realistic phone
    // viewport so the test checks role visibility rather than a tiny default
    // test surface that can trigger unrelated layout overflows.
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final client = MockClient((request) async {
      if (request.url.path == '/api/conversations') {
        return http.Response('{"conversations":[],"total":0}', 200);
      }
      if (request.url.path == '/api/contacts') {
        return http.Response('{"contacts":[],"total":0}', 200);
      }
      if (request.url.path == '/api/sparks') {
        return http.Response('{"sparks":[]}', 200);
      }
      return http.Response('{}', 200);
    });
    final state = AppState(api: Api(client: client), autoInit: false)
      ..api.token = 'admin-session'
      ..user = {'id': 'admin-1', 'role': 'admin'};

    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: const MaterialApp(home: Home()),
    ));
    await tester.pumpAndSettle();

    final navigation = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(
      navigation.destinations
          .cast<NavigationDestination>()
          .map((destination) => destination.label)
          .toList(),
      ['Chats', 'Contacts', 'Profile', 'Admin'],
    );
    expect(find.text('Business'), findsNothing);
    expect(find.text('School'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    client.close();
    state.dispose();
  });

  testWidgets(
      'ordinary accounts can discover and open business and school creation without memberships',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final client = MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/api/business/organizations') {
        return http.Response('{"organizations":[]}', 200);
      }
      if (request.method == 'GET' && request.url.path == '/api/schools') {
        return http.Response('{"schools":[]}', 200);
      }
      if (request.method == 'GET' &&
          request.url.path == '/api/schools/verification-requests') {
        return http.Response('{"requests":[],"reviewer":false}', 200);
      }
      if (request.method == 'GET' && request.url.path == '/api/conversations') {
        return http.Response('{"conversations":[],"total":0}', 200);
      }
      if (request.method == 'GET' && request.url.path == '/api/contacts') {
        return http.Response('{"contacts":[],"total":0}', 200);
      }
      if (request.method == 'GET' && request.url.path == '/api/sparks') {
        return http.Response('{"sparks":[]}', 200);
      }
      return http.Response('{}', 200);
    });
    final state = AppState(api: Api(client: client), autoInit: false)
      ..api.token = 'ordinary-user-session'
      ..user = {'id': 'ordinary-user', 'role': 'user'};

    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: const MaterialApp(home: Home()),
    ));
    await tester.pumpAndSettle();

    // Workspace tabs remain hidden until membership exists, but creation is
    // still discoverable from the ordinary user's primary chat screen.
    expect(find.text('Business'), findsNothing);
    expect(find.text('School'), findsNothing);
    expect(find.text('Workspaces'), findsOneWidget);

    await tester.tap(find.text('Workspaces'));
    await tester.pumpAndSettle();
    expect(find.text('Business workspace'), findsOneWidget);
    expect(find.text('School workspace'), findsOneWidget);

    await tester.tap(find.text('Business workspace'));
    await tester.pumpAndSettle();
    expect(find.text('Create business workspace'), findsOneWidget);
    Navigator.of(tester.element(find.text('Create business workspace'))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Workspaces'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('School workspace'));
    await tester.pumpAndSettle();
    expect(find.text('School workspace'), findsOneWidget);
    expect(find.text('Find your school'), findsOneWidget);
    // The school creation form is lower in the page, after the discovery and
    // invitation-joining controls.
    await tester.scrollUntilVisible(
      find.text('Create a school workspace'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Create a school workspace'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    client.close();
    state.dispose();
  });

  testWidgets(
      'Chatify exposes the professional light and dark color systems',
      (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>(
        create: (_) => AppState(autoInit: false),
        child: const ChatifyApp(),
      ),
    );

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme!.brightness, Brightness.light);
    expect(app.theme!.colorScheme.primary, const Color(0xFF176477));
    expect(app.theme!.colorScheme.secondary, const Color(0xFF8C5A22));
    expect(app.darkTheme!.brightness, Brightness.dark);
    expect(app.darkTheme!.colorScheme.primary, const Color(0xFF79C7C2));
    expect(app.darkTheme!.scaffoldBackgroundColor, const Color(0xFF0C1721));
  });

  test('school fee payment method labels are stable and legacy-safe', () {
    expect(schoolPaymentMethodLabel('mpesa_paybill'), 'M-Pesa Paybill');
    expect(schoolPaymentMethodLabel('mpesa_till'), 'M-Pesa Till');
    expect(schoolPaymentMethodLabel('mpesa_send_money'), 'M-Pesa Send Money');
    expect(schoolPaymentMethodLabel('bank'), 'Bank transfer');
    expect(schoolPaymentMethodLabel(null), '—');
    expect(schoolPaymentMethodLabel('unsupported'), '—');
  });

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('sparkle memory extraction works locally on decrypted message text', () {
    final candidates = extractMemoryCandidatesLocally(
        'Please remind me to call the clinic tomorrow at 10:30 AM.');
    expect(candidates, isNotEmpty);
    expect(candidates.any((item) => item['type'] == 'TASK'), isTrue);
    expect(candidates.any((item) => item['type'] == 'EVENT'), isTrue);
    final event = candidates.firstWhere((item) => item['type'] == 'EVENT');
    expect(event['date'], isNotNull);
    expect(event['time'], '10:30 AM');
  });

  test('memory date extraction validates explicit dates and relative dates',
      () {
    expect(memoryDateFromText('Meeting tomorrow', now: DateTime(2026, 10, 23)),
        DateTime(2026, 10, 24));
    expect(memoryDateFromText('Meet on 31 February 2027'), isNull);
    expect(
        memoryDateFromText('Meet on 24 October 2026'), DateTime(2026, 10, 24));
    expect(memoryDateFromText('29 february 2024'), DateTime(2024, 2, 29));
    expect(memoryDateFromText('29 February 2027'), isNull);
    expect(memoryDateFromText('tomorrow', now: DateTime(2026, 12, 31)),
        DateTime(2027, 1, 1));
    expect(memoryDateFromText('call at 10:30, order 42'), isNull);
    expect(memoryDateFromText('24 Octoberr 2026'), isNull);
  });

  test(
      'mention candidates exclude self and retain each selected participant ID',
      () {
    final candidates = eligibleMentionParticipants(
      [
        {'_id': 'current-user', 'name': 'Current User'},
        {'userId': 'person-1', 'name': 'Émily O'},
        {'_id': 'person-2', 'name': 'Emily O'},
      ],
      currentUserId: 'current-user',
      query: 'e',
    );

    expect(candidates.map((item) => item['userId'] ?? item['_id']),
        ['person-1', 'person-2']);
    expect(candidates.any((item) => item['_id'] == 'current-user'), isFalse);
    expect(
      eligibleMentionParticipants(
        [
          {'userId': 'person-1', 'name': 'Émily O'},
        ],
        currentUserId: 'current-user',
        query: 'ém',
      ).map((item) => item['userId']),
      ['person-1'],
    );
  });

  test(
      'dark mode is the first-run default and saved light preference is preserved',
      () async {
    SharedPreferences.setMockInitialValues({});
    final firstRun = AppState(
      api: Api(client: MockClient((_) async => http.Response('{}', 200))),
      autoInit: false,
    );
    await firstRun.init();
    expect(firstRun.themeMode, ThemeMode.dark);
    await firstRun.setDarkMode(false);

    final returningUser = AppState(
      api: Api(client: MockClient((_) async => http.Response('{}', 200))),
      autoInit: false,
    );
    await returningUser.init();
    expect(returningUser.themeMode, ThemeMode.light);
    firstRun.dispose();
    returningUser.dispose();
  });

  test('friendly errors hide transport and server implementation details', () {
    expect(
      friendlyErrorMessage(Exception('SocketException: Connection reset')),
      'Connect to the internet or switch on Wi-Fi to continue.',
    );
    expect(
      friendlyErrorMessage(ApiException(
          500, 'MongoServerError: connection refused at db.internal:27017')),
      'Service is temporarily unavailable. Please try again shortly.',
    );
    expect(
      friendlyErrorMessage(ApiException(
          400, 'FormatException: Unexpected token at package:chatify/api.dart')),
      'Something went wrong. Please try again.',
    );
    expect(
      friendlyErrorMessage(ApiException(400, 'This email is already registered.')),
      'This email is already registered.',
    );
    expect(
      friendlyErrorMessage(TimeoutException('request timed out')),
      'Connect to the internet or switch on Wi-Fi to continue.',
    );
  });

  test('Business API hides technical HTML response details', () async {
    final api = Api(
      client: MockClient((_) async => http.Response(
            '<!doctype html><html><body>Service unavailable</body></html>',
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          )),
    );

    await expectLater(
      api.call('GET', '/api/business/organizations'),
      throwsA(isA<ApiException>().having(
        (error) => error.message,
        'message',
        contains('unexpected response'),
      )),
    );
    api.client.close();
  });

  test('authenticated GET falls back to cached data when the network is lost',
      () async {
    SharedPreferences.setMockInitialValues({});
    final firstClient = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/conversations');
      return http.Response(
        '{"conversations":[{"_id":"conversation-1","lastMessage":{"text":"Previously received"}}]}',
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final firstApi = Api(client: firstClient)..token = 'offline-test-token';
    final online = await firstApi.call('GET', '/api/conversations');
    expect((online['conversations'] as List).single['_id'], 'conversation-1');
    final cachedWithoutNetwork = await firstApi.cachedGet('/api/conversations');
    expect((cachedWithoutNetwork?['conversations'] as List).single['_id'],
        'conversation-1');
    firstClient.close();

    final offlineClient = MockClient((_) async {
      throw http.ClientException('No internet connection');
    });
    final offlineApi = Api(client: offlineClient)..token = 'offline-test-token';
    final cached = await offlineApi.call('GET', '/api/conversations');
    expect((cached['conversations'] as List).single['lastMessage']['text'],
        'Previously received');
    expect(offlineApi.lastResponseFromCache, isTrue);
    expect(offlineApi.offlineDataMode, isTrue);

    final otherAccountClient = MockClient((_) async {
      throw http.ClientException('No internet connection');
    });
    final otherAccountApi = Api(client: otherAccountClient)
      ..token = 'a-different-account-token';
    await expectLater(
      otherAccountApi.call('GET', '/api/conversations'),
      throwsA(isA<http.ClientException>()),
    );
    offlineClient.close();
    otherAccountClient.close();
  });

  test('identical concurrent GET requests share one network request', () async {
    final response = Completer<http.Response>();
    var requestCount = 0;
    final client = MockClient((_) {
      requestCount++;
      return response.future;
    });
    final api = Api(client: client)..token = 'coalesced-get-account';

    final first = api.call('GET', '/api/profile');
    final second = api.call('GET', '/api/profile');
    await Future<void>.delayed(Duration.zero);
    expect(requestCount, 1);

    response.complete(http.Response('{"profile":{"id":"one"}}', 200));
    final results = await Future.wait([first, second]);
    expect(results[0], results[1]);
    expect(requestCount, 1);
    client.close();
  });

  test('payment initiation is never automatically replayed after timeout',
      () async {
    var requestCount = 0;
    final client = MockClient((_) async {
      requestCount++;
      throw TimeoutException('gateway timed out');
    });
    final api = Api(client: client)..token = 'payment-timeout-account';

    await expectLater(
      api.call('POST', '/api/payments/payment-1/initiate', {
        'phone': '254712345678',
      }),
      throwsA(isA<TimeoutException>()),
    );
    expect(requestCount, 1,
        reason: 'A timeout may occur after Safaricom has received the request.');
    client.close();
  });

  test('cached GET responses expire after seven days', () async {
    var now = DateTime.utc(2026, 10, 23, 12);
    final client = MockClient((_) async => http.Response('{"value":1}', 200));
    final api = Api(client: client, now: () => now)..token = 'expiry-account';
    await api.call('GET', '/api/profile');
    expect(await api.cachedGet('/api/profile'), {'value': 1});
    now = now.add(const Duration(days: 8));
    expect(await api.cachedGet('/api/profile'), isNull);
    client.close();
  });

  test('successful account mutations invalidate cached API responses',
      () async {
    SharedPreferences.setMockInitialValues({});
    var gets = 0;
    final client = MockClient((request) async {
      if (request.method == 'GET') {
        gets++;
        return http.Response('{"value":$gets}', 200);
      }
      return http.Response('{"ok":true}', 200);
    });
    final api = Api(client: client)..token = 'invalidate-account';
    await api.call('GET', '/api/profile');
    expect(await api.cachedGet('/api/profile'), {'value': 1});
    await api.call('PATCH', '/api/profile', {'name': 'Updated'});
    expect(await api.cachedGet('/api/profile'), isNull);
    client.close();
  });

  test('conversation snapshots are securely cached per account', () async {
    SharedPreferences.setMockInitialValues({});
    final first = Api()..token = 'snapshot-account-one';
    await first.writeConversationSnapshot('conversation-1', [
      {'_id': 'message-1', 'text': 'Saved encrypted history'}
    ]);
    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences
          .getKeys()
          .where((key) => key.startsWith('chatify_secure_messages_v1_')),
      isEmpty,
      reason:
          'Private conversation snapshots must not be persisted as plaintext preferences.',
    );
    expect(
      (await first.readConversationSnapshot('conversation-1'))!.single['_id'],
      'message-1',
    );

    final otherAccount = Api()..token = 'snapshot-account-two';
    expect(
      await otherAccount.readConversationSnapshot('conversation-1'),
      isNull,
    );
    first.client.close();
    otherAccount.client.close();
  });

  test(
      'outgoing encrypted messages persist only in secure storage and can be removed',
      () async {
    SharedPreferences.setMockInitialValues({});
    final api = Api()..token = 'outbox-account-token';
    const mutationId = '0123456789abcdef_ABC';
    await api.enqueueOutgoingMessage('conversation-1', {
      'clientMutationId': mutationId,
      'createdAt': '2026-10-22T04:00:00.000Z',
      'body': {
        'encryptionVersion': 1,
        'encryptedPayload': 'encrypted-envelope-not-plaintext',
        'clientMutationId': mutationId,
      },
    });
    // Retrying the same pending mutation after an app/API instance restart
    // must not create a second durable queue entry.
    await api.enqueueOutgoingMessage('conversation-1', {
      'clientMutationId': mutationId,
      'createdAt': '2026-10-22T04:00:00.000Z',
      'body': {
        'encryptionVersion': 1,
        'encryptedPayload': 'encrypted-envelope-not-plaintext',
        'clientMutationId': mutationId,
      },
    });
    final queued = await api.readOutgoingMessageOutbox('conversation-1');
    expect(queued, hasLength(1));
    expect(queued.single['clientMutationId'], mutationId);
    final restoredApi = Api()..token = 'outbox-account-token';
    await restoredApi.enqueueOutgoingMessage('conversation-1', {
      'clientMutationId': mutationId,
      'body': {
        'encryptionVersion': 1,
        'encryptedPayload': 'encrypted-envelope-not-plaintext',
        'clientMutationId': mutationId,
      },
    });
    expect(
        (await restoredApi.readOutgoingMessageOutbox('conversation-1'))
            .map((item) => item['clientMutationId']),
        [mutationId],
        reason:
            'A new API instance for the same account must recover the durable outbox.');
    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences
          .getKeys()
          .where((key) => key.startsWith('chatify_secure_outbox_v1_')),
      isEmpty,
      reason:
          'The offline outbox must not store private message payloads in plaintext preferences.',
    );
    final otherAccount = Api()..token = 'another-outbox-account-token';
    expect(await otherAccount.readOutgoingMessageOutbox('conversation-1'),
        isEmpty);
    await api.removeOutgoingMessageFromOutbox('conversation-1', mutationId);
    expect(await api.readOutgoingMessageOutbox('conversation-1'), isEmpty);
    api.client.close();
    restoredApi.client.close();
    otherAccount.client.close();
  });

  test('concurrent outgoing queue writes retain every stable message ID',
      () async {
    final api = Api()..token = 'concurrent-outbox-account';
    Future<void> enqueue(String id) => api.enqueueOutgoingMessage(
          'conversation-1',
          {
            'clientMutationId': id,
            'body': {'clientMutationId': id, 'ciphertext': 'encrypted'},
          },
        );

    await Future.wait([
      enqueue('mutation-concurrent-0001'),
      enqueue('mutation-concurrent-0002'),
      enqueue('mutation-concurrent-0003'),
    ]);
    final queued = await api.readOutgoingMessageOutbox('conversation-1');
    expect(
      queued.map((item) => item['clientMutationId']).toSet(),
      {
        'mutation-concurrent-0001',
        'mutation-concurrent-0002',
        'mutation-concurrent-0003',
      },
    );
    api.client.close();
  });

  test('an account switch cannot redirect an in-flight outbox write', () async {
    final api = Api()..token = 'original-outbox-account';
    final originalScope = api.accountScope;
    final write = api.enqueueOutgoingMessage('conversation-1', {
      'clientMutationId': 'mutation-account-switch-0001',
      'body': {'clientMutationId': 'mutation-account-switch-0001'},
    });
    api.token = 'new-outbox-account';
    await write;
    expect(
      (await api.readOutgoingMessageOutbox('conversation-1',
              accountScope: originalScope))
          .single['clientMutationId'],
      'mutation-account-switch-0001',
    );
    expect(await api.readOutgoingMessageOutbox('conversation-1'), isEmpty);
    api.client.close();
  });

  test('offline mutation storage scope changes with the authenticated account',
      () {
    final first = Api()..token = 'account-one-token';
    final second = Api()..token = 'account-two-token';
    expect(first.accountScope, isNotEmpty);
    expect(second.accountScope, isNot(first.accountScope));
    first.client.close();
    second.client.close();
  });

  test('temporary API failure preserves the stored login token', () async {
    SharedPreferences.setMockInitialValues({'token': 'existing-token'});
    final client = MockClient(
        (_) async => http.Response('{"error":"Temporarily unavailable"}', 503));
    final app = AppState(api: Api(client: client), autoInit: false);
    await app.init();
    expect(app.api.token, 'existing-token');
    expect(app.user, isNull);
    expect(app.restoreError, contains('temporarily unavailable'));
    client.close();
    app.dispose();
  });

  test('logout clears the account and stored token locally', () async {
    final client = MockClient((_) async => fail(
        'logout without a registered push token must not require the API'));
    final api = Api(client: client);
    await api.saveToken('account-session-token');
    final app = AppState(api: api, autoInit: false)..user = {'id': 'user-1'};

    await app.logout();

    expect(api.token, isNull);
    expect(app.user, isNull);
    expect((await SharedPreferences.getInstance()).getString('token'), isNull);
    client.close();
    app.dispose();
  });

  test('Kenyan M-Pesa numbers normalize before an STK request', () {
    expect(normalizeKenyanPhone('0712 345 678'), '254712345678');
    expect(normalizeKenyanPhone('+254 112 345 678'), '254112345678');
    expect(normalizeKenyanPhone('12345'), isNull);
  });

  test('message load merges socket arrivals without duplicate IDs', () {
    final socketMessage = {
      '_id': 'two',
      'text': 'socket arrival',
      'createdAt': '2026-10-03T10:00:00.000Z',
    };
    final merged = mergeMessages([
      socketMessage
    ], [
      {
        '_id': 'one',
        'text': 'earlier message',
        'createdAt': '2026-10-03T09:59:00.000Z',
      },
      {
        '_id': 'two',
        'text': 'fetched copy',
        'createdAt': '2026-10-03T10:00:00.000Z',
      },
    ]);
    expect(merged.map((message) => message['_id']), ['one', 'two']);
    expect(merged.last['text'], 'fetched copy');
  });

  test(
      'payment socket updates replace the matching card instead of duplicating it',
      () {
    final original = {'paymentId': 'pay-1', 'status': 'PENDING'};
    final updated =
        mergePayment([original], {'paymentId': 'pay-1', 'status': 'SUCCESS'});
    expect(updated, hasLength(1));
    expect(updated.single['status'], 'SUCCESS');
    expect(mergePayment(updated, {'paymentId': 'pay-2', 'status': 'PENDING'}),
        hasLength(2));
  });

  testWidgets('Chatify opens directly on the sign-in screen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ChangeNotifierProvider(
          create: (_) => AppState(), child: const ChatifyApp()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Chatify'), findsOneWidget);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);
    expect(find.text('Your people. Your conversations.'), findsNothing);
    expect(find.text('Create a new account'), findsOneWidget);
  });

  testWidgets('Business catalogue uses most of a phone viewport',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(390, 844));
    var businessBillingRequested = false;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.contains('/workspace-billing/business/')) {
        businessBillingRequested = true;
      }
      if (path == '/api/business/organizations') {
        return http.Response(
          '{"organizations":[{"_id":"org-1","name":"Demo Shop","slug":"demo-shop"}]}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path.endsWith('/dashboard')) {
        return http.Response('{"metrics":{}}', 200,
            headers: {'content-type': 'application/json'});
      }
      if (path.endsWith('/catalog')) {
        return http.Response('{"items":[{"_id":"item-1","name":"Phone"}]}', 200,
            headers: {'content-type': 'application/json'});
      }
      if (path.endsWith('/customers')) {
        return http.Response('{"customers":[]}', 200,
            headers: {'content-type': 'application/json'});
      }
      if (path.endsWith('/documents')) {
        return http.Response('{"documents":[]}', 200,
            headers: {'content-type': 'application/json'});
      }
      if (path.endsWith('/tasks')) {
        return http.Response('{"tasks":[]}', 200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response('{"error":"Unexpected request"}', 404,
          headers: {'content-type': 'application/json'});
    });
    final state = AppState(api: Api(client: client), autoInit: false)
      ..api.token = 'business-layout-account'
      ..user = {'id': 'business-owner'};
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: Size(390, 844)),
          child: Scaffold(body: BusinessHub()),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Phone'), findsOneWidget);
    expect(find.textContaining('Workspace billing'), findsNothing);
    expect(find.textContaining('Refresh billing'), findsNothing);
    expect(businessBillingRequested, isFalse);
    expect(tester.getSize(find.byType(TabBarView)).height, greaterThan(422));
    await tester.binding.setSurfaceSize(null);
    client.close();
    state.dispose();
  });

  testWidgets('Business records can be removed or archived with confirmation',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var catalogActive = true;
    var customerActive = true;
    final deletedRequests = <String>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/api/business/organizations') {
        return http.Response(
            '{"organizations":[{"_id":"org-1","name":"Demo Shop"}]}', 200);
      }
      if (request.method == 'GET' && path.endsWith('/dashboard')) {
        return http.Response('{"metrics":{}}', 200);
      }
      if (request.method == 'GET' && path.endsWith('/catalog')) {
        return http.Response(
            jsonEncode({
              'items': catalogActive
                  ? [
                      {'_id': 'catalog-1', 'name': 'Test Product'}
                    ]
                  : []
            }),
            200);
      }
      if (request.method == 'GET' && path.endsWith('/customers')) {
        return http.Response(
            jsonEncode({
              'customers': customerActive
                  ? [
                      {'_id': 'customer-1', 'name': 'Amina Customer'}
                    ]
                  : []
            }),
            200);
      }
      if (request.method == 'GET' &&
          (path.endsWith('/documents') || path.endsWith('/tasks'))) {
        return http.Response('{"documents":[],"tasks":[]}', 200);
      }
      if (request.method == 'DELETE') {
        deletedRequests.add('${request.method} $path');
        if (path.endsWith('/catalog/catalog-1')) catalogActive = false;
        if (path.endsWith('/customers/customer-1')) customerActive = false;
        return http.Response(
            path.contains('/customers/') ? '{"archived":true}' : '{"item":{}}',
            200);
      }
      return http.Response('{"error":"Unexpected request"}', 404);
    });
    final state = AppState(api: Api(client: client), autoInit: false)
      ..api.token = 'business-delete-account'
      ..user = {'id': 'business-owner'};
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: const MediaQuery(
          data: MediaQueryData(size: Size(390, 844)),
          child: Scaffold(body: BusinessHub()),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Test Product'), findsOneWidget);
    expect(
        find.byKey(const ValueKey('business-products or services-catalog-1')),
        findsOneWidget);
    await tester.drag(
        find.byKey(const ValueKey('business-products or services-catalog-1')),
        const Offset(240, 0));
    await tester.pumpAndSettle();
    expect(find.text('Remove catalogue item?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(deletedRequests,
        contains('DELETE /api/business/organizations/org-1/catalog/catalog-1'));
    expect(find.text('Test Product'), findsNothing);

    // "Customers" also labels the KPI card above the tabs. Target the
    // actual tab so the test exercises navigation rather than tapping a metric.
    final customersTab = find.descendant(
      of: find.byType(TabBar),
      matching: find.text('Customers'),
    );
    await tester.ensureVisible(customersTab);
    await tester.tap(customersTab);
    await tester.pumpAndSettle();
    expect(find.text('Amina Customer'), findsOneWidget);
    await tester.tap(find.byTooltip('Archive customer'));
    await tester.pumpAndSettle();
    expect(find.text('Archive customer?'), findsOneWidget);
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    expect(
        deletedRequests,
        contains(
            'DELETE /api/business/organizations/org-1/customers/customer-1'));
    expect(find.text('Amina Customer'), findsNothing);
    client.close();
    state.dispose();
  });

  testWidgets('profile picture keeps its full frame and opens an enlarged view',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    var profileImageRemovalSaved = false;
    final client = MockClient((request) async {
      if (request.method == 'PATCH' && request.url.path == '/api/users/me') {
        profileImageRemovalSaved =
            jsonDecode(request.body)['profileImage'] == null;
        return http.Response(
          jsonEncode({
            'user': {
              'id': 'profile-owner',
              'name': 'Profile Owner',
              'profileImage': null
            }
          }),
          200,
        );
      }
      return http.Response('{"error":"Not found"}', 404);
    });
    final state = AppState(api: Api(client: client), autoInit: false)
      ..user = {
        'id': 'profile-owner',
        'name': 'Profile Owner',
        'profileImage': 'https://images.example/profile.jpg',
      };
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: const MaterialApp(home: Scaffold(body: Profile())),
    ));
    await tester.pump();

    final preview = find.byKey(const ValueKey('profile-picture-preview'));
    expect(tester.getSize(preview), const Size(180, 220));
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.byTooltip('Close enlarged profile picture'), findsOneWidget);

    await tester.tap(find.byTooltip('Close enlarged profile picture'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
    await tester.tap(find.text('Remove profile picture'));
    await tester.pumpAndSettle();
    expect(find.text('Remove profile picture?'), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(profileImageRemovalSaved, isTrue);
    expect(find.text('Remove profile picture'), findsNothing);
    client.close();
    state.dispose();
  });

  testWidgets(
      'school fee form remains available when roster and balance calls fail',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path == '/api/schools') {
        return http.Response(
          '{"schools":[{"id":"school-1","name":"Demo School","role":"parent","paymentProfile":{"method":"mpesa_till","tillNumber":"123456"}}]}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path == '/api/schools/verification-requests') {
        return http.Response('{"reviewer":false,"requests":[]}', 200,
            headers: {'content-type': 'application/json'});
      }
      if (path.endsWith('/messages')) {
        return http.Response('{"messages":[],"total":0}', 200,
            headers: {'content-type': 'application/json'});
      }
      if (path.endsWith('/members')) {
        return http.Response('{"members":[],"total":0}', 200,
            headers: {'content-type': 'application/json'});
      }
      if (path.endsWith('/fees')) {
        return http.Response(
          '{"payments":[],"total":0,"paymentOptions":{"schoolName":"Demo School","configured":true,"method":"mpesa_till","tillNumber":"123456","officialPhone":"0712345678","darajaConfigured":true}}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path.endsWith('/students')) {
        return http.Response('{"error":"Roster unavailable"}', 503,
            headers: {'content-type': 'application/json'});
      }
      return http.Response('{"error":"Unexpected request"}', 404,
          headers: {'content-type': 'application/json'});
    });
    final state = AppState(api: Api(client: client), autoInit: false)
      ..api.token = 'school-parent-token'
      ..user = {
        'id': 'parent-1',
        'phone': '0711222333',
      };
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: const MaterialApp(home: SchoolWorkspacePage()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fees'));
    await tester.pumpAndSettle();

    final phoneField = find.byWidgetPredicate((widget) =>
        widget is TextField &&
        widget.decoration?.labelText ==
            'Your M-Pesa phone receiving the STK prompt');
    for (var i = 0; i < 5 && phoneField.evaluate().isEmpty; i++) {
      await tester.dragFrom(const Offset(400, 1100), const Offset(0, -800));
      await tester.pumpAndSettle();
    }
    expect(phoneField, findsOneWidget);
    expect(tester.widget<TextField>(phoneField).controller?.text, '0711222333');
    await tester.enterText(phoneField, '0700111222');
    expect(tester.widget<TextField>(phoneField).controller?.text, '0700111222');

    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    expect(find.text('Send Money (0712345678)'), findsWidgets);
    await tester.tap(find.text('Send Money (0712345678)').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('The app will record this as pending'),
        findsOneWidget);

    client.close();
    state.dispose();
  });

  testWidgets('school learner register table shows parent contact columns',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final requestedPaths = <String>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      requestedPaths.add('${request.url.path}?${request.url.query}');
      if (path == '/api/schools') {
        return http.Response(
          '{"schools":[{"id":"school-1","name":"Demo School","role":"admin","isOwner":true}]}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path == '/api/schools/verification-requests') {
        return http.Response('{"reviewer":false,"requests":[]}', 200,
            headers: {'content-type': 'application/json'});
      }
      if (path.endsWith('/messages')) {
        return http.Response('{"messages":[],"total":0}', 200,
            headers: {'content-type': 'application/json'});
      }
      if (path.endsWith('/members')) {
        return http.Response('{"members":[],"total":0}', 200,
            headers: {'content-type': 'application/json'});
      }
      if (path.endsWith('/students')) {
        final page = request.url.queryParameters['page'];
        final learner = page == '2'
            ? '{"_id":"student-2","admissionNumber":"A-105","fullName":"Test Page Two","className":"Grade 5","guardianName":"Test Guardian Two","guardianPhone":"0700000002","guardianEmail":"guardian-two@example.test"}'
            : '{"_id":"student-1","admissionNumber":"A-104","fullName":"Amina Otieno","className":"Grade 4","guardianName":"Ruth Otieno","guardianPhone":"0712345678","guardianEmail":"ruth@example.test"}';
        return http.Response(
          '{"students":[$learner],"total":51}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{"error":"Unexpected request"}', 404,
          headers: {'content-type': 'application/json'});
    });
    final state = AppState(api: Api(client: client), autoInit: false)
      ..api.token = 'school-admin-token'
      ..user = {'id': 'admin-1'};
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: const MaterialApp(home: SchoolWorkspacePage()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Demo School'), findsOneWidget,
        reason: 'Requested API paths: ${requestedPaths.join(', ')}');
    await tester.scrollUntilVisible(
      find.text('Students'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    final studentsTab = find.text('Students');
    await tester.tap(studentsTab);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
    await tester.pumpAndSettle();

    expect(find.byType(DataTable), findsOneWidget,
        reason: 'Requested API paths: ${requestedPaths.join(', ')}');
    expect(find.text('Parent / guardian'), findsWidgets);
    expect(find.text('Phone'), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Ruth Otieno'), findsOneWidget);
    expect(find.text('0712345678'), findsOneWidget);
    expect(find.text('ruth@example.test'), findsOneWidget);
    expect(find.text('Page 1 of 2 · 51 records'), findsOneWidget);
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(requestedPaths,
        contains('/api/schools/school-1/students?page=2&limit=50'));
    expect(find.text('Test Page Two'), findsOneWidget);

    client.close();
    state.dispose();
  });

  testWidgets(
      'admin control center exposes overview, people, payments and health',
      (tester) async {
    final client = MockClient((request) async {
      if (request.url.path == '/api/status') {
        return http.Response(
          '{"status":"operational","notice":"Observed service status.","components":[{"name":"Database","status":"operational"}]}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path == '/api/admin/overview') {
        return http.Response(
          '{"stats":{"totalUsers":12,"activeUsers":10,"verifiedUsers":9,"totalBusinesses":3,"businessCustomers":20,"catalogItems":8,"totalConversations":14,"totalMessages":50,"totalMemories":6,"openCases":2,"pendingPayments":1,"failedPayments":0,"successfulPaymentAmount":1200,"newUsers24h":2,"newMessages24h":7,"newBusinesses24h":1},"recentUsers":[],"recentPayments":[]}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path == '/api/admin/users') {
        return http.Response(
          '{"users":[{"_id":"u-1","name":"Amina","email":"amina@example.test","role":"user","status":"active","emailVerified":true}],"total":1}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path == '/api/admin/payments') {
        return http.Response(
          '{"payments":[{"paymentId":"pay-1","amount":1200,"status":"PENDING","provider":"mock","description":"Order payment"}],"total":1}',
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{"error":"Unexpected request"}', 404);
    });
    final state = AppState(api: Api(client: client), autoInit: false)
      ..api.token = 'admin-session'
      ..user = {'id': 'admin-1', 'role': 'admin'};
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: const MaterialApp(
        home: Scaffold(body: AdminDashboard()),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Chatify Control Center'), findsOneWidget);
    expect(find.text('Service health'), findsOneWidget);
    expect(find.text('Action center'), findsOneWidget);
    await tester.tap(find.text('Manage accounts'));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    expect(find.text('People and access'), findsOneWidget);
    expect(find.text('Amina'), findsOneWidget);
    final paymentsTab = find.text('Payments').first;
    await tester.ensureVisible(paymentsTab);
    await tester.tap(paymentsTab);
    await tester.pumpAndSettle();
    expect(find.text('Payment operations'), findsOneWidget);
    expect(find.text('Order payment'), findsOneWidget);
    client.close();
    state.dispose();
  });

  testWidgets('Spark views persist and Memory cards show useful details',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    var activeSpark = <String, dynamic>{};
    final otherSpark = <String, dynamic>{
      '_id': 'external-1',
      'text': 'A contact moment',
      'hasViewed': false,
      'isMine': false,
      'authorName': 'Ari Contact',
    };
    final deletedMemories = <String>{};
    final deletionCalls = <String>[];
    var deletedContact = false;
    var viewCalls = 0;
    final requestedPaths = <String>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      requestedPaths.add('${request.method} $path?${request.url.query}');
      if (request.method == 'GET' && path == '/api/conversations')
        return http.Response('{"conversations":[],"total":0}', 200);
      if (request.method == 'GET' && path == '/api/contacts')
        return http.Response(
            jsonEncode({
              'contacts': [
                if (!deletedContact)
                  {
                    'id': 'contact-1',
                    'userId': 'contact-user-1',
                    'name': 'Ari Contact',
                    'phone': '254712345678',
                    'email': 'ari@example.test'
                  }
              ],
              'total': deletedContact ? 0 : 1
            }),
            200);
      if (request.method == 'GET' && path == '/api/sparks')
        return http.Response(
            jsonEncode({
              'sparks': [
                if (activeSpark.isNotEmpty) activeSpark,
                if (activeSpark.isNotEmpty)
                  {
                    '_id': 'spark-older',
                    'authorId': 'user-1',
                    'authorName': 'Miriam',
                    'text': 'An older own Spark',
                    'isMine': true,
                    'hasViewed': false,
                    'createdAt': DateTime.now()
                        .subtract(const Duration(hours: 1))
                        .toIso8601String(),
                    'expiresAt': DateTime.now()
                        .add(const Duration(hours: 23))
                        .toIso8601String(),
                  },
                otherSpark,
              ]
            }),
            200);
      if (request.method == 'POST' && path == '/api/sparks') {
        activeSpark = {
          '_id': 'spark-1',
          'authorId': 'user-1',
          'authorName': 'Miriam',
          'mediaType': 'text',
          'mediaUrl': '',
          'text': 'A shared moment',
          'hasViewed': false,
          'isMine': true,
          'createdAt': DateTime.now().toIso8601String(),
          'expiresAt':
              DateTime.now().add(const Duration(hours: 24)).toIso8601String(),
        };
        return http.Response(jsonEncode({'spark': activeSpark}), 201);
      }
      if (request.method == 'POST' && path == '/api/sparks/external-1/view') {
        viewCalls++;
        otherSpark['hasViewed'] = true;
        return http.Response('{"ok":true}', 200);
      }
      if (request.method == 'DELETE' && path == '/api/sparks/spark-1') {
        deletionCalls.add('${request.method} $path');
        activeSpark = {};
        return http.Response('{"success":true}', 200);
      }
      if (request.method == 'DELETE' && path == '/api/contacts/contact-1') {
        deletionCalls.add('${request.method} $path');
        deletedContact = true;
        return http.Response('', 204);
      }
      if (request.method == 'GET' && path == '/api/memories')
        return http.Response(
            jsonEncode({
              'memories': [
                {
                  '_id': 'memory-1',
                  'type': 'TASK',
                  'title': 'Project meeting',
                  'description': 'Tomorrow',
                  'personName': 'Ari Contact',
                  'conversationId': 'conversation-1',
                  'date': '2026-10-24T00:00:00.000Z',
                  'time': '10:00 AM',
                  'location': 'Nairobi',
                  'completed': false
                },
                {
                  '_id': 'memory-swipe',
                  'type': 'TASK',
                  'title': 'Swipe task',
                  'description': 'Review notes',
                  'completed': false
                }
              ]
                  .where((memory) => !deletedMemories.contains(memory['_id']))
                  .toList(),
              'total': 2 - deletedMemories.length
            }),
            200);
      if (request.method == 'DELETE' && path.startsWith('/api/memories/')) {
        deletedMemories.add(path.split('/').last);
        deletionCalls.add('${request.method} $path');
        return http.Response('', 204);
      }
      if (request.method == 'PATCH' && path.startsWith('/api/memories/')) {
        return http.Response('{"memory":{"completed":true}}', 200);
      }
      return http.Response('{"error":"Unexpected request"}', 404);
    });
    final state = AppState(api: Api(client: client), autoInit: false)
      ..api.token = 'test-session'
      ..user = {'id': 'user-1', 'name': 'Miriam'};
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state,
        child: MaterialApp(
            theme: ThemeData(platform: TargetPlatform.android),
            builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(size: const Size(390, 1600)),
                  child: child!,
                ),
            home: const Home())));
    await tester.pumpAndSettle();
    await tester.tapAt(
        tester.getCenter(find.text('Your Spark')) + const Offset(0, -30));
    await tester.pumpAndSettle();
    expect(find.text('Text Spark'), findsOneWidget);
    expect(find.text('Photo Spark'), findsOneWidget);
    expect(find.text('Video Spark'), findsOneWidget);
    await tester.tap(find.text('Text Spark'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'A shared moment');
    await tester.tap(find.text('Share Spark'));
    await tester.pumpAndSettle();
    await tester.tapAt(
        tester.getCenter(find.text('Your Spark')) + const Offset(0, -30));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byTooltip('Close Spark viewer'), findsOneWidget,
        reason: 'Tapping the active Your Spark circle should open the viewer.');
    expect(find.text('A shared moment'), findsNWidgets(3),
        reason:
            'The shared text should appear in the preview and viewer content.');
    expect(find.text('An older own Spark'), findsNothing,
        reason: 'The owner viewer starts on the selected current Spark.');
    await tester.tap(find.byTooltip('Close Spark viewer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('A contact moment').first);
    // Sparkle particles intentionally animate continuously while a Spark is open.
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('A contact moment'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('spark-glitter-overlay')), findsOneWidget);
    await tester.tap(find.byTooltip('Close Spark viewer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(viewCalls, 1);
    expect(otherSpark['hasViewed'], isTrue);
    expect(find.text('Your Spark'), findsOneWidget);
    expect(find.text('A shared moment'), findsOneWidget,
        reason: 'The own Spark content belongs inside the Your Spark circle.');
    await tester.tapAt(
        tester.getCenter(find.text('Your Spark')) + const Offset(0, -30));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byTooltip('Delete Spark'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete Spark'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Delete this Spark?'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(deletionCalls, contains('DELETE /api/sparks/spark-1'));
    expect(find.text('A shared moment'), findsNothing);
    await tester.tap(find.widgetWithText(SegmentedButton<bool>, 'Memories'));
    await tester.pumpAndSettle();
    expect(find.textContaining('With Ari Contact'), findsOneWidget,
        reason: requestedPaths.join('\n'));
    expect(find.text('Time: 10:00 AM'), findsOneWidget);
    expect(find.text('Place: Nairobi'), findsOneWidget);
    expect(find.text('Open conversation'), findsOneWidget);
    expect(find.text('Project meeting'), findsOneWidget);
    expect(find.text('Mark complete'), findsNWidgets(2));
    expect(find.byTooltip('Delete saved memory'), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.text('Mark complete').first).dy,
      greaterThan(tester.getTopLeft(find.text('Tomorrow')).dy),
      reason: 'Memory actions should sit below the content on a narrow screen.',
    );
    await tester.tap(find.byTooltip('Delete saved memory').first);
    await tester.pumpAndSettle();
    expect(find.text('Delete saved memory?'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(deletionCalls, contains('DELETE /api/memories/memory-1'));
    expect(find.text('Project meeting'), findsNothing);
    final contactsDestination = find.text('Contacts').last;
    await tester.tap(contactsDestination);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Saved contacts'), findsOneWidget);
    expect(find.text('Ari Contact'), findsOneWidget);
    final savedContactTile = find.byKey(
      const ValueKey('saved-contact-contact-1'),
    );
    expect(savedContactTile, findsOneWidget);
    await tester.ensureVisible(savedContactTile);
    expect(tester.widget<Dismissible>(savedContactTile).direction,
        DismissDirection.startToEnd,
        reason:
            'platform=${Theme.of(tester.element(savedContactTile)).platform}, '
            'size=${MediaQuery.sizeOf(tester.element(savedContactTile))}');
    await tester.dragFrom(
      tester.getCenter(savedContactTile),
      const Offset(420, 0),
      touchSlopY: 0,
    );
    await tester.pumpAndSettle();
    expect(find.text('Remove saved contact?'), findsOneWidget);
    await tester.tap(find.text('Remove').last);
    await tester.pumpAndSettle();
    expect(deletionCalls, contains('DELETE /api/contacts/contact-1'));
    await tester.pumpWidget(const SizedBox.shrink());
    client.close();
    state.dispose();
  });

  testWidgets(
      'Spark video surface toggles playback and releases its controller',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final oldPlatform = VideoPlayerPlatform.instance;
    final videoPlatform = _FakeVideoPlayerPlatform();
    VideoPlayerPlatform.instance = videoPlatform;
    addTearDown(() => VideoPlayerPlatform.instance = oldPlatform);
    final client = MockClient((request) async {
      if (request.url.path == '/api/sparks') {
        return http.Response(
          jsonEncode({
            'sparks': [
              {
                '_id': 'video-spark',
                'authorId': 'user-1',
                'authorName': 'Miriam',
                'isMine': true,
                'hasViewed': false,
                'mediaType': 'video',
                'mediaUrl':
                    'https://res.cloudinary.com/demo/video/upload/v1/clip.mp4',
                'createdAt': DateTime.now().toIso8601String(),
                'expiresAt': DateTime.now()
                    .add(const Duration(hours: 24))
                    .toIso8601String(),
              }
            ],
          }),
          200,
        );
      }
      return http.Response('{}', 200);
    });
    final state = AppState(api: Api(client: client), autoInit: false)
      ..api.token = 'spark-video-token'
      ..user = {'id': 'user-1', 'name': 'Miriam'};
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: Home(),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pump();

    await tester.tapAt(
        tester.getCenter(find.text('Your Spark')) + const Offset(0, -30));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.byTooltip('Close Spark viewer'), findsOneWidget);
    expect(videoPlatform.playCalls, 1,
        reason:
            'Viewer initialization should attempt autoplay; created: ${videoPlatform.requestedUris}');
    expect(
        videoPlatform.requestedUris,
        everyElement(
            'https://res.cloudinary.com/demo/video/upload/v1/clip.mp4'));

    await tester.tapAt(const Offset(200, 450));
    await tester.pump();
    expect(videoPlatform.pauseCalls, 1,
        reason: 'Tapping the video surface should pause playback.');
    await tester.tapAt(const Offset(200, 450));
    await tester.pump();
    expect(videoPlatform.playCalls, 2,
        reason: 'Tapping the paused video surface should resume playback.');

    await tester.tap(find.byTooltip('Close Spark viewer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();
    expect(videoPlatform.disposeCalls, greaterThanOrEqualTo(1));
    await tester.tapAt(
        tester.getCenter(find.text('Your Spark')) + const Offset(0, -30));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.byTooltip('Close Spark viewer'), findsOneWidget,
        reason:
            'The viewer should be usable again after disposing its player.');
    expect(videoPlatform.playCalls, 3);

    await tester.tap(find.byTooltip('Close Spark viewer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpWidget(const SizedBox.shrink());
    client.close();
    state.dispose();
  });

  testWidgets('Registration form exposes editable identity and password fields',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ChangeNotifierProvider(
          create: (_) => AppState(), child: const ChatifyApp()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create a new account'));
    await tester.pumpAndSettle();
    expect(find.text('Full name'), findsOneWidget);
    expect(find.text('Email address'), findsOneWidget);
    expect(find.text('Create account'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextField, 'Full name'), 'Alice');
    await tester.enterText(
        find.widgetWithText(TextField, 'Email address'), 'alice@example.test');
    await tester.enterText(
        find.widgetWithText(TextField, 'Password'), 'password123');
    expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Full name'))
            .controller!
            .text,
        'Alice');
    expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Email address'))
            .controller!
            .text,
        'alice@example.test');
  });

  test('device-token DELETE sends the token in its JSON request body',
      () async {
    SharedPreferences.setMockInitialValues({});
    String? requestBody;
    final client = MockClient((request) async {
      expect(request.method, 'DELETE');
      expect(request.url.path, '/api/devices');
      requestBody = request.body;
      return http.Response('', 204);
    });
    final api = Api(client: client)..token = 'test-auth-token';
    await api.call('DELETE', '/api/devices', {'token': 'fcm-token'});
    expect(requestBody, '{"token":"fcm-token"}');
    client.close();
  });

  testWidgets('payment card shows amount, state, mock label and payer action',
      (tester) async {
    var tapped = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: PaymentCard(
      payment: {
        'paymentId': 'demo-id',
        'payerId': 'payer',
        'amount': 250,
        'description': 'Shared lunch',
        'recipientPhone': '254712345678',
        'status': 'PENDING',
        'provider': 'mock'
      },
      currentUserId: 'payer',
      onRefresh: () {},
      onPay: () => tapped = true,
    ))));
    expect(find.text('Shared lunch'), findsOneWidget);
    expect(find.text('KSh 250 · PENDING · To 254712345678 · Local demo'),
        findsOneWidget);
    await tester.tap(find.text('Pay with M-Pesa'));
    expect(tapped, isTrue);
  });
}
