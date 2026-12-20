part of '../../../main.dart';

class Chat extends StatefulWidget {
  final Map<String, dynamic> conversation;
  // Optional editable draft for a product enquiry; it is only sent after the user taps Send.
  final String? initialMessage;
  const Chat({super.key, required this.conversation, this.initialMessage});
  @override
  State<Chat> createState() => _ChatState();
}

// Owns the active conversation UI: loads messages, listens for real-time events, and sends message actions.
class _ChatState extends State<Chat> {
  final input = TextEditingController();
  final searchInput = TextEditingController();
  final ScrollController _messagesScrollController = ScrollController();
  Timer? _typingTimer;
  Timer? _remoteTypingTimer;
  bool _isTyping = false;
  List<dynamic> messages = [];
  List<dynamic> payments = [];
  // Suggestions remain in UI state until the user explicitly saves a Memory Card.
  List<Map<String, dynamic>> memorySuggestions = [];
  String? memorySuggestionSourceId;
  bool savingMemorySuggestion = false;
  final Set<String> _checkedMemoryMessageIds = {};
  final Set<String> _dismissedMemoryMessageIds = {};
  final Set<String> _savedMemoryMessageIds = {};
  final Set<String> mentionedUserIds = {};
  final Map<String, String> _mentionedNamesById = {};
  List<Map<String, dynamic>> _mentionSuggestions = [];
  int _mentionStart = -1;
  int _mentionCursor = -1;
  int _mentionActiveIndex = 0;
  bool _savedMemoryMessageIdsLoaded = false;
  bool showClosedPayments = false;
  String expiry = 'NONE';
  String? reply;
  String? typingUser;
  bool searching = false;
  bool sending = false;
  // Keep the mutation ID for a failed draft so retrying after a timeout cannot duplicate it.
  String? _pendingMutationId;
  String? _pendingMutationText;
  final Set<String> onlineIds = {};
  io.Socket? socket;
  bool loading = true;
  bool _socketConnectedOnce = false;
  bool _flushingOutbox = false;
  bool _incomingCallDialogShown = false;
  String? _socketToken;
  String? loadError;
  bool showingOfflineData = false;
  AppState get app => context.read<AppState>();

  @override
  void initState() {
    super.initState();
    if (widget.initialMessage != null &&
        widget.initialMessage!.trim().isNotEmpty) {
      input.text = widget.initialMessage!.trim();
      input.selection = TextSelection.collapsed(offset: input.text.length);
    }
    app.addListener(_syncPresence);
    _syncPresence();
    load();
    connect();
  }

  // Resolve the other member from the conversation payload. The API normally
  // populates participants with user names, but support both id/_id and nested
  // user objects so the header still works across older conversation responses.
  String? _directPeerName() {
    if (widget.conversation['type'] != 'direct') return null;
    final participants = widget.conversation['participants'];
    if (participants is! List) return null;

    final currentUserIds = <String>{
      app.user?['id']?.toString() ?? '',
      app.user?['_id']?.toString() ?? '',
    }..remove('');
    Map<String, dynamic>? fallbackParticipant;

    for (final rawParticipant in participants) {
      if (rawParticipant is! Map) continue;
      final participant = Map<String, dynamic>.from(rawParticipant);
      final nestedUser = participant['user'] is Map
          ? Map<String, dynamic>.from(participant['user'] as Map)
          : <String, dynamic>{};
      final rawId = participant['_id'] ??
          participant['id'] ??
          nestedUser['_id'] ??
          nestedUser['id'];
      final participantId = rawId?.toString() ?? '';

      // Never accidentally show the signed-in user's own name as the chat peer.
      if (participantId.isNotEmpty && currentUserIds.contains(participantId)) {
        continue;
      }
      fallbackParticipant ??= participant;

      final name = (participant['name'] ??
              nestedUser['name'] ??
              participant['username'] ??
              nestedUser['username'] ??
              participant['displayName'] ??
              nestedUser['displayName'] ??
              '')
          .toString()
          .trim();
      if (name.isNotEmpty) return name;
    }

    final fallback = fallbackParticipant;
    if (fallback == null) return null;
    final nestedUser = fallback['user'] is Map
        ? Map<String, dynamic>.from(fallback['user'] as Map)
        : <String, dynamic>{};
    final fallbackName = (fallback['name'] ??
            nestedUser['name'] ??
            fallback['username'] ??
            nestedUser['username'] ??
            '')
        .toString()
        .trim();
    return fallbackName.isEmpty ? null : fallbackName;
  }

  String? _directPeerLastSeenLabel() {
    if (widget.conversation['type'] != 'direct') return null;
    final participants = widget.conversation['participants'];
    if (participants is! List) return null;
    final currentIds = {
      app.user?['id']?.toString() ?? '',
      app.user?['_id']?.toString() ?? '',
    };
    for (final raw in participants) {
      if (raw is! Map) continue;
      final participant = Map<String, dynamic>.from(raw);
      final id = (participant['_id'] ?? participant['id'])?.toString() ?? '';
      if (currentIds.contains(id)) continue;
      final privacy = participant['privacy'];
      if (privacy is Map && privacy['lastSeen'] == false) return null;
      final value =
          DateTime.tryParse(participant['lastSeen']?.toString() ?? '');
      if (value == null) return null;
      final elapsed = DateTime.now().difference(value.toLocal());
      if (elapsed.inMinutes < 1) return 'Last seen just now';
      if (elapsed.inHours < 1) return 'Last seen ${elapsed.inMinutes}m ago';
      if (elapsed.inDays < 1) return 'Last seen ${elapsed.inHours}h ago';
      return 'Last seen ${value.toLocal().day}/${value.toLocal().month}/${value.toLocal().year}';
    }
    return null;
  }

  void _recordPeerOffline(dynamic event) {
    if (event is! Map || event['lastSeen'] == null) return;
    final peerId = _directPeerId();
    if (peerId == null || event['userId']?.toString() != peerId) return;
    final participants = widget.conversation['participants'];
    if (participants is! List) return;
    final updated = participants.map((raw) {
      if (raw is! Map) return raw;
      final participant = Map<String, dynamic>.from(raw);
      if ((participant['_id'] ?? participant['id'])?.toString() == peerId) {
        participant['lastSeen'] = event['lastSeen'];
      }
      return participant;
    }).toList();
    widget.conversation['participants'] = updated;
  }

  String? _directPeerId() {
    if (widget.conversation['type'] != 'direct') return null;
    final participants = widget.conversation['participants'];
    if (participants is! List) return null;
    final currentUserIds = <String>{
      app.user?['id']?.toString() ?? '',
      app.user?['_id']?.toString() ?? '',
    }..remove('');
    for (final participant in participants) {
      if (participant is! Map) continue;
      final nestedUser =
          participant['user'] is Map ? participant['user'] as Map : null;
      final rawId = participant['_id'] ??
          participant['id'] ??
          nestedUser?['_id'] ??
          nestedUser?['id'];
      if (rawId == null) continue;
      final id = rawId.toString();
      if (id.isNotEmpty && !currentUserIds.contains(id)) return id;
    }
    return null;
  }

  void _syncPresence() {
    if (!mounted) return;
    // Password changes rotate JWTs. Rebuild an active chat socket before it retries
    // with the revoked token; initial connection is handled by initState below.
    final currentToken = app.api.token;
    if (_socketToken != null && currentToken != _socketToken) connect();
    final peerId = _directPeerId();
    final shouldBeOnline = peerId != null && app.onlineUserIds.contains(peerId);
    final isOnline = peerId != null && onlineIds.contains(peerId);
    if (shouldBeOnline == isOnline) return;
    setState(() {
      onlineIds.clear();
      if (peerId != null && app.onlineUserIds.contains(peerId)) {
        onlineIds.add(peerId);
      }
    });
  }

  void _scrollToLatestMessage() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_messagesScrollController.hasClients) return;
      final position = _messagesScrollController.position;
      if (!position.hasContentDimensions) return;
      _messagesScrollController.animateTo(
        position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  void _stopTyping() {
    _typingTimer?.cancel();
    _typingTimer = null;
    if (_isTyping) {
      socket?.emit('typing:stop', widget.conversation['_id']);
      _isTyping = false;
    }
  }

  void _handleTyping(String value) {
    if (value.trim().isEmpty) {
      _stopTyping();
      return;
    }
    if (!_isTyping) {
      socket?.emit('typing:start', widget.conversation['_id']);
      _isTyping = true;
    }
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(milliseconds: 1600), _stopTyping);
  }

  String _participantId(dynamic participant) {
    if (participant is Map) {
      return (participant['_id'] ?? participant['id'] ?? '').toString();
    }
    return participant?.toString() ?? '';
  }

  Future<Map<String, dynamic>> _encryptTextPayload(String plaintext) async {
    final senderId = app.user?['id']?.toString() ?? '';
    final ownPublicKey = await app.ensureEncryptionKey();
    final publicKeys = <String, String>{};
    for (final participant
        in List<dynamic>.from(widget.conversation['participants'] ?? [])) {
      if (participant is! Map) continue;
      final id = _participantId(participant);
      if (id.isEmpty) continue;
      if (id == senderId) {
        publicKeys[id] = ownPublicKey;
        continue;
      }
      final key = participant['encryptionPublicKey']?.toString();
      if (key == null || key.isEmpty) {
        throw StateError(
            'Every conversation member must open the latest Chatify version once to enable encrypted messaging.');
      }
      publicKeys[id] = key;
    }
    return ChatifyE2EE.instance.encryptText(
      senderId: senderId,
      conversationId: widget.conversation['_id'].toString(),
      plaintext: plaintext,
      participantPublicKeys: publicKeys,
      registeredSenderPublicKey: ownPublicKey,
    );
  }

  Future<Map<String, dynamic>> _decryptMessage(Map<String, dynamic> raw) async {
    if (raw['encryptionVersion'] != 1 ||
        raw['encryptedPayload'] is! String ||
        raw['deletedAt'] != null ||
        raw['expiredAt'] != null) {
      return raw;
    }
    final currentId = app.user?['id']?.toString() ?? '';
    final senderId = _participantId(raw['senderId']);
    String? senderPublicKey;
    if (senderId == currentId) {
      senderPublicKey = app.user?['encryptionPublicKey']?.toString();
      if (senderPublicKey == null || senderPublicKey.isEmpty) {
        senderPublicKey = await app.ensureEncryptionKey();
      }
    } else {
      for (final participant
          in List<dynamic>.from(widget.conversation['participants'] ?? [])) {
        if (participant is Map && _participantId(participant) == senderId) {
          senderPublicKey = participant['encryptionPublicKey']?.toString();
          break;
        }
      }
    }
    try {
      if (senderPublicKey == null || senderPublicKey.isEmpty) {
        throw StateError('The sender public key is unavailable.');
      }
      final clearText = await ChatifyE2EE.instance.decryptText(
        accountId: currentId,
        conversationId: widget.conversation['_id'].toString(),
        senderPublicKey: senderPublicKey,
        encryptedPayload: raw['encryptedPayload'].toString(),
        registeredAccountPublicKey:
            app.user?['encryptionPublicKey']?.toString(),
      );
      return <String, dynamic>{
        ...raw,
        'text': clearText,
        'decryptionFailed': false
      };
    } catch (_) {
      return <String, dynamic>{
        ...raw,
        'text': '🔒 Unable to decrypt this message on this device.',
        'decryptionFailed': true,
      };
    }
  }

  Future<void> _persistConversationMessages() async {
    final conversationId = widget.conversation['_id']?.toString();
    if (conversationId == null || conversationId.isEmpty || messages.isEmpty) {
      return;
    }
    // Keep the encrypted payload, not its decrypted plaintext, for E2EE messages.
    // The snapshot itself is written through FlutterSecureStorage.
    final snapshot = messages.whereType<Map>().map((message) {
      final copy = Map<String, dynamic>.from(message);
      if (copy['encryptionVersion'] == 1 &&
          copy['encryptedPayload'] is String) {
        copy.remove('text');
        copy.remove('decryptionFailed');
      }
      return copy;
    }).toList();
    await app.api.writeConversationSnapshot(conversationId, snapshot);
  }

  Future<void> load() async {
    final conversationId = widget.conversation['_id']?.toString() ?? '';
    // Hydrate the last saved history before attempting the network. This avoids
    // an empty chat or spinner when a previously opened conversation is offline.
    try {
      final cachedConversation =
          await app.api.readConversationMetadata(conversationId);
      if (cachedConversation != null) {
        widget.conversation.addAll(cachedConversation);
      }
      final cached = await app.api.readConversationSnapshot(conversationId);
      if (cached != null && cached.isNotEmpty && mounted && messages.isEmpty) {
        final hydrated = await Future.wait(cached.map((raw) async {
          if (raw is Map)
            return _decryptMessage(Map<String, dynamic>.from(raw));
          return raw;
        }));
        if (mounted) {
          setState(() {
            messages = mergeMessages(messages, hydrated);
            loading = false;
            loadError = null;
            showingOfflineData = true;
          });
          _scrollToLatestMessage();
        }
      }
    } catch (_) {
      // Fall through to API cache/network loading if local hydration fails.
    }
    try {
      // Fetch conversation metadata and messages together: these are independent
      // requests, and serialising them adds a full network round-trip to every
      // conversation open (especially noticeable on mobile connections).
      final results = await Future.wait([
        app.api.call('GET', '/api/conversations/${widget.conversation['_id']}'),
        app.api.call(
            'GET', '/api/conversations/${widget.conversation['_id']}/messages'),
      ]);
      final detail = results[0];
      widget.conversation
          .addAll(Map<String, dynamic>.from(detail['conversation']));
      unawaited(app.api
          .writeConversationMetadata(conversationId, widget.conversation));
      final fetched = List<dynamic>.from(results[1]['messages'] ?? []);
      final decryptedFetched = await Future.wait(fetched.map((raw) async {
        if (raw is Map) return _decryptMessage(Map<String, dynamic>.from(raw));
        return raw;
      }));
      if (mounted) {
        setState(() {
          messages = mergeMessages(messages, decryptedFetched);
          loading = false;
          loadError = null;
          showingOfflineData = app.api.offlineDataMode;
        });
        unawaited(_persistConversationMessages());
        _scrollToLatestMessage();
        // Inspect recent text messages automatically; users do not need the manual-save menu.
        _scanRecentMessagesForMemory(fetched);
        // A successful history refresh is also a recovery opportunity for any
        // securely queued messages whose previous retry was interrupted.
        unawaited(_flushOutgoingMessages());
      }

      // Payment history is supplementary. Do not keep the whole conversation
      // behind a spinner while an unrelated payments endpoint responds slowly.
      unawaited(() async {
        try {
          final paymentResult = await app.api.call('GET', '/api/payments');
          final conversationPayments =
              List<dynamic>.from(paymentResult['payments'] ?? [])
                  .where((item) =>
                      item is Map &&
                      item['conversationId']?.toString() ==
                          widget.conversation['_id']?.toString())
                  .toList();
          if (mounted) setState(() => payments = conversationPayments);
        } catch (_) {
          // Payment history is optional; the chat remains usable without it.
        }
      }());

      // Delivery receipts are also non-blocking; message content is already visible.
      for (final item in fetched) {
        if (item is Map &&
            item['senderId']?.toString() != app.user?['id']?.toString()) {
          unawaited(markReceived(item['_id'].toString()));
        }
      }
    } catch (error) {
      if (messages.isEmpty) {
        loadError = friendlyErrorMessage(error);
      } else {
        // Keep readable cached history visible if the refresh fails.
        loadError = null;
        showingOfflineData = true;
      }
    }
    if (mounted && loading) {
      setState(() => loading = false);
      _scrollToLatestMessage();
    }
  }

  Future<void> _flushOutgoingMessages() async {
    final conversationId = widget.conversation['_id']?.toString();
    final accountScope = app.api.accountScope;
    if (_flushingOutbox ||
        conversationId == null ||
        conversationId.isEmpty ||
        app.api.token == null ||
        app.api.token!.isEmpty) return;
    _flushingOutbox = true;
    var sentAny = false;
    try {
      final queued = await app.api.readOutgoingMessageOutbox(conversationId,
          accountScope: accountScope);
      for (final item in queued) {
        if (app.api.accountScope != accountScope) break;
        final mutationId = item['clientMutationId']?.toString();
        final rawBody = item['body'];
        if (mutationId == null || rawBody is! Map) continue;
        try {
          // Reusing the same mutation ID makes a retry safe even if the server
          // accepted the message but the original HTTP response was lost.
          final body = Map<String, dynamic>.from(rawBody);
          final result = await app.api.call(
              'POST', '/api/conversations/$conversationId/messages', body);
          await app.api.removeOutgoingMessageFromOutbox(
              conversationId, mutationId,
              accountScope: accountScope);
          messages.removeWhere((message) =>
              message is Map &&
              message['_id']?.toString() == 'local_$mutationId');
          if (result['message'] is Map) {
            final sent = await _decryptMessage(
                Map<String, dynamic>.from(result['message']));
            if (mounted)
              setState(() => messages = mergeMessages(messages, [sent]));
          }
          sentAny = true;
        } catch (_) {
          // Preserve the item and stop. The next connection/retry will resume
          // from the same idempotency key instead of losing or duplicating it.
          break;
        }
      }
      if (sentAny && mounted) {
        unawaited(_persistConversationMessages());
        unawaited(load());
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Queued messages sent successfully.')));
      }
    } catch (_) {
      // Secure storage errors never fall back to plaintext or discard queued data.
    } finally {
      _flushingOutbox = false;
    }
  }

  Future<void> _startCall(String callType) async {
    final activeSocket = socket;
    final peerId = _directPeerId();
    final conversationId = widget.conversation['_id']?.toString() ?? '';
    if (activeSocket == null ||
        !activeSocket.connected ||
        peerId == null ||
        conversationId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Connect to Chatify to start a call.')));
      return;
    }
    final callId =
        'c${DateTime.now().microsecondsSinceEpoch}_${app.user?['id'] ?? app.user?['_id'] ?? 'u'}';
    final callRoute = Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ChatifyCallScreen(
        socket: activeSocket,
        callId: callId,
        conversationId: conversationId,
        peerId: peerId,
        peerName: _directPeerName() ?? 'Chatify contact',
        callType: callType,
        isCaller: true,
        loadIceServers: () => app.api.call('GET', '/api/calls/ice-servers'),
      ),
    ));
    activeSocket.emit('call:invite', {
      'callId': callId,
      'conversationId': conversationId,
      'calleeId': peerId,
      'callType': callType,
    });
    await callRoute;
  }

  Future<void> _handleIncomingCall(dynamic data) async {
    if (!mounted ||
        _incomingCallDialogShown ||
        data is! Map ||
        widget.conversation['type'] != 'direct' ||
        data['conversationId']?.toString() !=
            widget.conversation['_id']?.toString() ||
        data['calleeId']?.toString() !=
            (app.user?['id'] ?? app.user?['_id'])?.toString()) return;
    final callId = data['callId']?.toString() ?? '';
    final callerId = data['callerId']?.toString() ?? '';
    final callType = data['callType']?.toString() ?? '';
    if (callId.isEmpty ||
        callerId != _directPeerId() ||
        !['audio', 'video'].contains(callType)) return;
    _incomingCallDialogShown = true;
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(callType == 'video'
            ? 'Incoming video call'
            : 'Incoming voice call'),
        content: Text('${_directPeerName() ?? 'Your contact'} is calling you.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Decline'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.call),
            label: const Text('Answer'),
          ),
        ],
      ),
    );
    _incomingCallDialogShown = false;
    if (!mounted || socket == null) return;
    if (accepted != true) {
      socket!.emit('call:reject', {'callId': callId});
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ChatifyCallScreen(
        socket: socket!,
        callId: callId,
        conversationId: widget.conversation['_id'].toString(),
        peerId: callerId,
        peerName: _directPeerName() ?? 'Chatify contact',
        callType: callType,
        isCaller: false,
        loadIceServers: () => app.api.call('GET', '/api/calls/ice-servers'),
      ),
    ));
  }

  void connect() {
    socket?.dispose();
    final token = app.api.token;
    _socketToken = token;
    if (token == null || token.isEmpty) return;
    socket = io.io(
      app.api.base,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .setAuth({'token': token})
          .enableReconnection()
          .setReconnectionAttempts(999999)
          .setReconnectionDelay(1000)
          .setReconnectionDelayMax(5000)
          .disableAutoConnect()
          .build(),
    );
    socket!.onConnect((_) {
      socket!.emit('conversation:join', widget.conversation['_id']);
      unawaited(_flushOutgoingMessages());
      // A long-idle socket can reconnect after messages were sent on another
      // device. Fetch the durable server history after reconnect to fill gaps.
      // Also refresh on the first successful connection after starting offline;
      // that is when this device needs to catch up with messages sent elsewhere.
      if (_socketConnectedOnce ||
          showingOfflineData ||
          app.api.offlineDataMode) {
        unawaited(load());
      }
      _socketConnectedOnce = true;
    });
    socket!.on('call:incoming', _handleIncomingCall);
    socket!.on('call:error', (data) {
      if (!mounted || data is! Map) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(friendlyErrorMessage(
              Exception(
                  data['message']?.toString() ?? 'Call could not be started.'),
              fallback: 'Call could not be started. Please try again.'))));
    });
    socket!.on('typing:start', (data) {
      if (!mounted ||
          data is! Map ||
          data['userId']?.toString() == app.user?['id']?.toString()) {
        return;
      }
      final userId = data['userId']?.toString();
      if (userId == null || userId.isEmpty) return;
      _remoteTypingTimer?.cancel();
      setState(() => typingUser = userId);
      // Recover automatically if a stop event is lost during a reconnect.
      _remoteTypingTimer = Timer(const Duration(seconds: 3), () {
        if (mounted && typingUser == userId) {
          setState(() => typingUser = null);
        }
      });
    });
    socket!.on('typing:stop', (data) {
      if (!mounted || data is! Map) return;
      if (typingUser == data['userId']?.toString()) {
        _remoteTypingTimer?.cancel();
        setState(() => typingUser = null);
      }
    });
    socket!.on('user:online', (data) {
      final peerId = _directPeerId();
      if (data is Map &&
          mounted &&
          peerId != null &&
          data['userId']?.toString() == peerId) {
        setState(() => onlineIds.add(peerId));
      }
    });
    socket!.on('user:offline', (data) {
      final peerId = _directPeerId();
      if (data is Map &&
          mounted &&
          peerId != null &&
          data['userId']?.toString() == peerId) {
        setState(() {
          onlineIds.remove(peerId);
          _recordPeerOffline(data);
        });
      }
    });
    socket!.on('message:new', (data) async {
      if (!mounted || data is! Map) return;
      if (data['conversationId']?.toString() ==
          widget.conversation['_id']?.toString()) {
        final incoming = await _decryptMessage(Map<String, dynamic>.from(data));
        if (!mounted) return;
        final id = incoming['_id']?.toString();
        if (id == null ||
            !messages
                .any((item) => item is Map && item['_id']?.toString() == id)) {
          setState(() => messages = mergeMessages(messages, [incoming]));
          unawaited(_persistConversationMessages());
          _scrollToLatestMessage();
          // Detect meaningful information in new live messages.
          _detectMemoryForMessage(incoming);
        }
        if (id != null &&
            incoming['senderId']?.toString() != app.user?['id']?.toString()) {
          markReceived(id);
        }
      }
    });
    socket!.on('payment:updated', (data) {
      if (!mounted ||
          data is! Map ||
          data['conversationId']?.toString() !=
              widget.conversation['_id']?.toString()) {
        return;
      }
      final incoming = Map<String, dynamic>.from(data);
      final id = incoming['paymentId']?.toString();
      if (id == null) return;
      setState(() => payments = mergePayment(payments, incoming));
    });
    socket!.on('message:deleted', (data) {
      if (!mounted ||
          data is! Map ||
          data['conversationId']?.toString() !=
              widget.conversation['_id']?.toString()) {
        return;
      }
      final index = messages.indexWhere((m) =>
          m is Map && m['_id']?.toString() == data['messageId']?.toString());
      if (index < 0) return;
      setState(() {
        final copy = Map<String, dynamic>.from(messages[index]);
        copy['deletedAt'] =
            data['deletedAt'] ?? DateTime.now().toIso8601String();
        copy['text'] = '';
        copy['encryptedPayload'] = null;
        copy['encryptionVersion'] = null;
        copy['mediaUrl'] = null;
        copy['messageType'] = 'text';
        copy['reactions'] = [];
        messages[index] = copy;
      });
      unawaited(_persistConversationMessages());
    });
    socket!.on('message:expired', (data) {
      if (!mounted || data is! Map) return;
      final index = messages.indexWhere((m) =>
          m is Map && m['_id']?.toString() == data['messageId']?.toString());
      if (index >= 0) {
        setState(() {
          final copy = Map<String, dynamic>.from(messages[index]);
          copy['expiredAt'] = DateTime.now().toIso8601String();
          copy['text'] = '';
          copy['encryptedPayload'] = null;
          copy['encryptionVersion'] = null;
          copy['mediaUrl'] = null;
          messages[index] = copy;
        });
        unawaited(_persistConversationMessages());
      }
    });
    socket!.on(
        'message:delivered', (data) => updateMessageState(data, 'deliveredTo'));
    socket!.on('message:read', (data) => updateMessageState(data, 'readBy'));
    // Register all listeners before opening the socket so the first incoming
    // event cannot race listener setup on fast connections.
    socket!.connect();
  }

  void updateMessageState(dynamic data, String field) {
    if (!mounted || data is! Map) return;
    final index = messages.indexWhere((item) =>
        item is Map &&
        item['_id']?.toString() == data['messageId']?.toString());
    if (index < 0) return;
    setState(() {
      final updated = Map<String, dynamic>.from(messages[index]);
      final ids = List<dynamic>.from(updated[field] ?? []);
      if (!ids.any((id) => id.toString() == data['userId']?.toString())) {
        ids.add(data['userId']);
      }
      updated[field] = ids;
      messages[index] = updated;
    });
    unawaited(_persistConversationMessages());
  }

  Future<void> markReceived(String id) async {
    try {
      await app.api.call('POST', '/api/messages/$id/delivered', {});
      await app.api.call('POST', '/api/messages/$id/read', {});
    } catch (_) {}
  }

  String _newClientMutationId() {
    const alphabet =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-';
    final random = math.Random.secure();
    return List.generate(32, (_) => alphabet[random.nextInt(alphabet.length)])
        .join();
  }

  Future<void> _chooseMention() async {
    final participants = eligibleMentionParticipants(
      List<dynamic>.from(widget.conversation['participants'] ?? const []),
      currentUserId: _authenticatedUserId(app.user),
      limit: 50,
    );
    final selected = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: participants.map((person) {
            final identifier = _mentionDisambiguator(
              person,
              List<dynamic>.from(
                  widget.conversation['participants'] ?? const []),
            );
            return ListTile(
              leading: const Icon(Icons.alternate_email),
              title: Text(person['name']?.toString() ?? 'Chat member'),
              subtitle: identifier.isEmpty ? null : Text(identifier),
              onTap: () => Navigator.pop(sheetContext, person),
            );
          }).toList(),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    final id = _conversationParticipantId(selected);
    final name = selected['name']?.toString().trim() ?? '';
    if (id.isEmpty || name.isEmpty) return;
    final spacer = input.text.isEmpty || input.text.endsWith(' ') ? '' : ' ';
    final text = '${input.text}$spacer@$name ';
    input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    mentionedUserIds.add(id);
    _mentionedNamesById[id] = name;
    _composerChanged(text);
    setState(() {});
  }

  void _composerChanged(String value) {
    _handleTyping(value);
    final staleMentions = mentionedUserIds.where((id) {
      final name = _mentionedNamesById[id];
      return name == null || !value.contains('@$name');
    }).toList();
    for (final id in staleMentions) {
      mentionedUserIds.remove(id);
      _mentionedNamesById.remove(id);
    }
    final cursor = input.selection.extentOffset.clamp(0, value.length);
    final at = value.lastIndexOf('@', math.max(0, cursor - 1));
    if (at < 0 ||
        (at > 0 && !RegExp(r'[\s([{!?,.;:]').hasMatch(value[at - 1]))) {
      if (_mentionSuggestions.isNotEmpty && mounted) {
        setState(() => _mentionSuggestions = []);
      }
      _mentionStart = -1;
      return;
    }
    final query = value.substring(at + 1, cursor);
    if (query.length > 80 || query.contains('\n') || query.contains('\r')) {
      _mentionSuggestions = [];
      _mentionStart = -1;
      return;
    }
    final participants = eligibleMentionParticipants(
      List<dynamic>.from(widget.conversation['participants'] ?? const []),
      currentUserId: _authenticatedUserId(app.user),
      query: query,
    );
    if (!listEquals(_mentionSuggestions, participants) ||
        _mentionStart != at ||
        _mentionCursor != cursor) {
      setState(() {
        _mentionSuggestions = participants;
        _mentionStart = at;
        _mentionCursor = cursor;
        _mentionActiveIndex = 0;
      });
    }
  }

  void _selectMention(Map<String, dynamic> selected) {
    final id = _conversationParticipantId(selected);
    final name = selected['name']?.toString().trim() ?? '';
    if (id.isEmpty || name.isEmpty || _mentionStart < 0) return;
    final currentId = _authenticatedUserId(app.user);
    final stillMember = eligibleMentionParticipants(
      List<dynamic>.from(widget.conversation['participants'] ?? const []),
      currentUserId: currentId,
      query: name,
      limit: 50,
    ).any((participant) => _conversationParticipantId(participant) == id);
    if (!stillMember) {
      setState(() => _mentionSuggestions = []);
      return;
    }
    final cursor = input.selection.extentOffset.clamp(0, input.text.length);
    final suffix = input.text.substring(cursor);
    final prefix = input.text.substring(0, _mentionStart);
    final insert = '@$name ';
    final text = '$prefix$insert$suffix';
    final nextCursor = prefix.length + insert.length;
    input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: nextCursor),
    );
    mentionedUserIds.add(id);
    _mentionedNamesById[id] = name;
    _mentionSuggestions = [];
    _mentionStart = -1;
    _composerChanged(text);
  }

  Widget _renderMessageText(String text, dynamic mentionIds) {
    if (mentionIds is! List || mentionIds.isEmpty) return Text(text);
    final participants = List<dynamic>.from(
      widget.conversation['participants'] ?? const [],
    ).whereType<Map>();
    final namesById = <String, String>{};
    for (final participant in participants) {
      final id = _conversationParticipantId(participant);
      final name = participant['name']?.toString();
      if (name != null && name.isNotEmpty) namesById[id] = name;
    }
    final spans = <TextSpan>[];
    var cursor = 0;
    for (final rawId in mentionIds) {
      final name = namesById[rawId.toString()];
      if (name == null) continue;
      final token = '@$name';
      final start = text.indexOf(token, cursor);
      if (start < 0) continue;
      if (start > cursor)
        spans.add(TextSpan(text: text.substring(cursor, start)));
      final end = start + token.length;
      spans.add(TextSpan(
        text: token,
        style: TextStyle(
          color: Theme.of(context).colorScheme.tertiary,
          fontWeight: FontWeight.w700,
        ),
      ));
      cursor = end;
    }
    if (cursor == 0) return Text(text);
    if (cursor < text.length) spans.add(TextSpan(text: text.substring(cursor)));
    return Text.rich(TextSpan(children: spans));
  }

  Future<void> send() async {
    final text = input.text.trim();
    if (text.isEmpty || sending) return;
    if (text.length > 5000) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Messages must be 5,000 characters or fewer.')));
      return;
    }
    _stopTyping();
    final clientMutationId =
        _pendingMutationText == text && _pendingMutationId != null
            ? _pendingMutationId!
            : _newClientMutationId();
    _pendingMutationText = text;
    _pendingMutationId = clientMutationId;
    Map<String, dynamic>? queuedBody;
    setState(() => sending = true);
    try {
      final encrypted = await _encryptTextPayload(text);
      final body = <String, dynamic>{
        ...encrypted,
        'mentions': mentionedUserIds.toList(),
        'clientMutationId': clientMutationId,
        'expiryType': expiry,
        'expiresInSeconds': expiry == 'AFTER_TIME' ? 3600 : null,
        'replyTo': reply,
      };
      queuedBody = body;
      final result = await app.api.call('POST',
          '/api/conversations/${widget.conversation['_id']}/messages', body);
      if (!mounted) return;
      final sent =
          await _decryptMessage(Map<String, dynamic>.from(result['message']));
      final sentId = sent['_id']?.toString();
      setState(() {
        if (sentId == null ||
            !messages.any(
                (item) => item is Map && item['_id']?.toString() == sentId)) {
          messages = mergeMessages(messages, [sent]);
        }
        reply = null;
        mentionedUserIds.clear();
        _mentionedNamesById.clear();
      });
      unawaited(_persistConversationMessages());
      input.clear();
      if (_pendingMutationId == clientMutationId) {
        _pendingMutationId = null;
        _pendingMutationText = null;
      }
      _scrollToLatestMessage();
      _detectMemoryForMessage(sent);
    } catch (error) {
      final shouldQueue = queuedBody != null &&
          (error is! ApiException || error.statusCode >= 500);
      if (shouldQueue) {
        try {
          final conversationId = widget.conversation['_id'].toString();
          final createdAt = DateTime.now().toUtc().toIso8601String();
          await app.api.enqueueOutgoingMessage(conversationId, {
            'clientMutationId': clientMutationId,
            'body': queuedBody,
            'createdAt': createdAt,
          });
          final pendingMessage = <String, dynamic>{
            ...queuedBody,
            '_id': 'local_$clientMutationId',
            'conversationId': conversationId,
            'senderId': app.user?['id']?.toString(),
            'createdAt': createdAt,
            'pending': true,
          };
          final decryptedPending = await _decryptMessage(pendingMessage);
          if (mounted) {
            setState(() {
              messages = mergeMessages(messages, [decryptedPending]);
              reply = null;
            });
            input.clear();
            _pendingMutationId = null;
            _pendingMutationText = null;
            unawaited(_persistConversationMessages());
            _scrollToLatestMessage();
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text(
                    'No connection. Your encrypted message is saved securely and will send when you reconnect.')));
            if (socket?.connected == true) unawaited(_flushOutgoingMessages());
          }
        } catch (queueError) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(
                    'Message could not be sent or safely queued. Please check your connection and try again.')));
          }
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> requestMpesa() async {
    // This menu is for requesting money from the contact only.
    // Person-to-person "Send Money" is intentionally not offered here.
    final mode = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('M-Pesa'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.storefront_outlined),
              title: const Text('Lipa na Till'),
              subtitle:
                  const Text('Pay a shop using its Buy Goods Till number'),
              onTap: () => Navigator.pop(dialog, 'till'),
            ),
            ListTile(
              leading: const Icon(Icons.receipt_long_outlined),
              title: const Text('Lipa na Paybill'),
              subtitle: const Text(
                  'Pay a business using its Paybill and account number'),
              onTap: () => Navigator.pop(dialog, 'paybill'),
            ),
            ListTile(
              leading: const Icon(Icons.person_pin_circle_outlined),
              title: const Text('Lipa to this contact'),
              subtitle: const Text(
                  'Send an STK prompt using this contact’s merchant checkout'),
              onTap: () => Navigator.pop(dialog, 'contact'),
            ),
            ListTile(
              leading: const Icon(Icons.call_received),
              title: const Text('Receive Money'),
              subtitle: const Text('Request money from this contact'),
              onTap: () => Navigator.pop(dialog, 'receive'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (!mounted || mode == null) return;

    // A personal contact is not a merchant checkout. Standard Daraja STK Push
    // only charges a payer against an authorized Till/Paybill shortcode; it cannot
    // transfer funds directly to an ordinary personal phone number. For contacts,
    // use the recipient's registered phone and hand off to the sender's M-Pesa USSD
    // menu instead of blocking on a merchant payment-profile configuration.
    if (mode == 'contact') {
      final me =
          app.user?['_id']?.toString() ?? app.user?['id']?.toString() ?? '';
      final participants =
          List<dynamic>.from(widget.conversation['participants'] ?? []);
      final other = participants.whereType<Map>().firstWhere((p) {
        final nested = p['user'] is Map ? p['user'] as Map : null;
        final id = (p['_id'] ??
                p['id'] ??
                p['userId'] ??
                nested?['_id'] ??
                nested?['id'])
            ?.toString();
        return id != null && id.isNotEmpty && id != me;
      }, orElse: () => <String, dynamic>{});
      final nested = other['user'] is Map ? other['user'] as Map : null;
      var recipientRaw = (other['mpesaPhone'] ??
              other['phone'] ??
              nested?['mpesaPhone'] ??
              nested?['phone'] ??
              '')
          .toString()
          .trim();
      final recipientId = (other['_id'] ??
                  other['id'] ??
                  other['userId'] ??
                  nested?['_id'] ??
                  nested?['id'])
              ?.toString() ??
          '';
      // Contacts endpoint exposes the registered phone for saved contacts if the
      // conversation projection did not include it.
      if (recipientRaw.isEmpty && recipientId.isNotEmpty) {
        try {
          final directory = await app.api.call('GET', '/api/contacts');
          final entries = List<dynamic>.from(directory['contacts'] ?? []);
          final contact = entries.whereType<Map>().firstWhere(
                (entry) => (entry['userId'] ?? '').toString() == recipientId,
                orElse: () => <String, dynamic>{},
              );
          recipientRaw = (contact['phone'] ?? '').toString().trim();
        } catch (_) {
          // Show an actionable message below; never substitute the sender's phone.
        }
      }
      final recipientPhone = normalizeKenyanPhone(recipientRaw);
      if (recipientPhone == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
              'This contact’s registered phone number is unavailable. Refresh the conversation or save the contact, then try again.',
            ),
            duration: Duration(seconds: 5),
          ));
        }
        return;
      }

      if (!mounted) return;

      final amount = TextEditingController();
      final senderPhone = TextEditingController(
        text: app.user?['mpesaPhone']?.toString() ??
            app.user?['phone']?.toString() ??
            '',
      );
      final formKey = GlobalKey<FormState>();
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Lipa to this contact'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    initialValue: recipientPhone,
                    readOnly: true,
                    decoration: const InputDecoration(
                      labelText: 'Recipient’s registered M-Pesa number',
                      helperText: 'Loaded from this contact’s Chatify account.',
                    ),
                  ),
                  TextFormField(
                    controller: amount,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Amount (KSh)'),
                    validator: (value) {
                      final n = int.tryParse((value ?? '').trim());
                      return n == null || n < 1 || n > 150000
                          ? 'Enter KSh 1–150,000'
                          : null;
                    },
                  ),
                  TextFormField(
                    controller: senderPhone,
                    readOnly: true,
                    decoration: const InputDecoration(
                      labelText: 'Your registered M-Pesa number',
                      helperText:
                          'Loaded from account creation. The M-Pesa menu uses the active SIM on this device.',
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Personal Send Money transfers go to the registered contact number. Safaricom does not support a direct-to-person STK prompt using a personal phone number; you will confirm the recipient and amount in M-Pesa. No payment is recorded as successful by Chatify.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() ?? false) {
                  Navigator.pop(dialog, true);
                }
              },
              child: const Text('Open M-Pesa'),
            ),
          ],
        ),
      );
      if (accepted == true && mounted) {
        final normalizedSender = normalizeKenyanPhone(senderPhone.text);
        final amountValue = int.parse(amount.text.trim());
        await Clipboard.setData(ClipboardData(text: recipientPhone));
        try {
          final opened = await launchUrl(
            Uri(scheme: 'tel', path: '*334#'),
            mode: LaunchMode.externalApplication,
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(opened
                  ? 'M-Pesa menu opened. Recipient $recipientPhone copied. Choose Send Money, enter KSh $amountValue, and confirm the recipient before entering your PIN.'
                  : 'Recipient $recipientPhone copied. Open M-Pesa on ${normalizedSender ?? senderPhone.text.trim()}, choose Send Money, and enter KSh $amountValue.'),
              duration: const Duration(seconds: 7),
            ));
          }
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(
                'Recipient $recipientPhone copied. Open M-Pesa, choose Send Money, and enter KSh $amountValue.',
              ),
              duration: const Duration(seconds: 7),
            ));
          }
        }
      }
      amount.dispose();
      senderPhone.dispose();
      return;
    }

    // Till and Paybill require merchant-authorized STK Push credentials and a
    // matching configured shortcode. Personal contacts do not use this path.
    if (mode == 'till' || mode == 'paybill') {
      final isTill = mode == 'till';
      final isPaybill = mode == 'paybill';
      final isContact = mode == 'contact';
      final storefrontSlug =
          widget.conversation['businessStorefrontSlug']?.toString();
      String sellerId = '';
      Map<String, dynamic>? merchantPaymentProfile;
      try {
        Map<String, dynamic>? profileResponse;
        if (storefrontSlug != null && storefrontSlug.isNotEmpty) {
          final result = await app.api.call(
            'GET',
            '/api/storefront/${Uri.encodeComponent(storefrontSlug)}',
          );
          final store = result['storefront'];
          if (store is Map && store['paymentProfile'] is Map) {
            profileResponse =
                Map<String, dynamic>.from(store['paymentProfile'] as Map);
          }
        } else {
          final participants =
              List<dynamic>.from(widget.conversation['participants'] ?? []);
          final currentIds = <String>{
            app.user?['_id']?.toString() ?? '',
            app.user?['id']?.toString() ?? '',
          }..remove('');
          for (final raw in participants) {
            if (raw is! Map) continue;
            final nested = raw['user'] is Map ? raw['user'] as Map : null;
            final id =
                (raw['_id'] ?? raw['id'] ?? raw['userId'])?.toString() ?? '';
            final candidateId = id.isNotEmpty
                ? id
                : (nested?['_id'] ?? nested?['id'])?.toString() ?? '';
            if (candidateId.isNotEmpty && !currentIds.contains(candidateId)) {
              sellerId = candidateId;
              break;
            }
          }
          if (sellerId.isNotEmpty) {
            final result = await app.api.call(
              'GET',
              '/api/storefront/by-seller/${Uri.encodeComponent(sellerId)}/payment-profile',
            );
            if (result['paymentProfile'] is Map) {
              profileResponse =
                  Map<String, dynamic>.from(result['paymentProfile'] as Map);
            }
          }
        }
        merchantPaymentProfile = profileResponse;
      } catch (_) {
        // Keep the failure actionable below; do not silently redirect payment to another shortcode.
      }

      final merchantMethod = merchantPaymentProfile?['method']?.toString();
      if (merchantPaymentProfile == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(isContact
                ? 'No Till or Paybill is configured for this contact’s business. No STK prompt was sent. A saved phone number alone cannot receive an STK checkout; ask the contact to configure a merchant Till/Paybill or use the app’s supported manual Send Money flow.'
                : 'This business has no configured M-Pesa Till or Paybill. No STK prompt was sent. Ask the merchant to configure a payment method before trying again.'),
            duration: const Duration(seconds: 7),
          ));
        }
        return;
      }
      if ((isTill && merchantMethod != 'mpesa_till') ||
          (isPaybill && merchantMethod != 'mpesa_paybill')) {
        final configuredMethod = merchantMethod == 'mpesa_till'
            ? 'Till only'
            : merchantMethod == 'mpesa_paybill'
                ? 'Paybill only'
                : 'no supported checkout method';
        final nextStep = merchantMethod == 'mpesa_till'
            ? 'Choose Lipa na Till.'
            : merchantMethod == 'mpesa_paybill'
                ? 'Choose Lipa na Paybill.'
                : 'Ask the merchant to configure a Till or Paybill.';
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'This merchant has $configuredMethod configured. $nextStep No STK prompt was sent.'),
            duration: const Duration(seconds: 6),
          ));
        }
        return;
      }

      final merchantNumber = TextEditingController(
        text: isTill
            ? (merchantPaymentProfile['tillNumber']?.toString() ?? '')
            : (merchantPaymentProfile['paybillNumber']?.toString() ?? ''),
      );
      final accountNumber = TextEditingController(
        text: merchantPaymentProfile['accountNumber']?.toString() ?? '',
      );
      final paymentAmount = TextEditingController();
      final payerPhone = TextEditingController(
        text: app.user?['mpesaPhone']?.toString() ??
            app.user?['phone']?.toString() ??
            '',
      );
      final description = TextEditingController(
        text: isContact
            ? 'Payment to contact'
            : (isTill ? 'Buy Goods payment' : 'Paybill payment'),
      );
      final formKey = GlobalKey<FormState>();
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(isContact
              ? 'Lipa to this contact'
              : (isTill ? 'Lipa na Till' : 'Lipa na Paybill')),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!isContact)
                    TextFormField(
                      controller: merchantNumber,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: isTill
                            ? 'Buy Goods Till number'
                            : 'Paybill business number',
                        helperText:
                            'Prefilled from this business. STK requires this number to match the merchant-authorized shortcode.',
                      ),
                      validator: (value) {
                        final number = (value ?? '').trim();
                        return number.length >= 5 &&
                                number.length <= 10 &&
                                int.tryParse(number) != null
                            ? null
                            : 'Enter a valid 5–10 digit number';
                      },
                    ),
                  if (isPaybill)
                    TextFormField(
                      controller: accountNumber,
                      decoration: const InputDecoration(
                        labelText: 'Account/reference (optional)',
                        helperText:
                            'The merchant checkout generates a payment reference for reconciliation.',
                      ),
                    ),
                  TextFormField(
                    controller: paymentAmount,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Amount (KSh)'),
                    validator: (value) {
                      final amountValue = int.tryParse((value ?? '').trim());
                      return amountValue == null ||
                              amountValue < 1 ||
                              amountValue > 150000
                          ? 'Enter KSh 1–150,000'
                          : null;
                    },
                  ),
                  TextFormField(
                    controller: payerPhone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Your M-Pesa phone number',
                      helperText: 'The STK prompt will be sent to this number.',
                    ),
                    validator: (value) =>
                        normalizeKenyanPhone(value ?? '') == null
                            ? 'Enter a valid Kenyan M-Pesa number'
                            : null,
                  ),
                  TextFormField(
                    controller: description,
                    maxLength: 80,
                    decoration:
                        const InputDecoration(labelText: 'Payment description'),
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? 'Enter a payment description'
                        : null,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'The STK prompt is sent to your saved default M-Pesa number (you can edit it above). The merchant receives payment through their configured Till/Paybill, not their personal phone number. A contact phone number alone cannot be used as an STK merchant destination. Check the amount and recipient before entering your PIN; a prompt is not proof of payment.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() ?? false) {
                  Navigator.pop(dialog, true);
                }
              },
              child: const Text('Review STK payment'),
            ),
          ],
        ),
      );

      if (confirmed == true && mounted) {
        final baseAmount = int.parse(paymentAmount.text.trim());
        final acceptPayment = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('Confirm M-Pesa payment'),
            content: Text(
              'Merchant: ${isContact ? 'this contact' : (isTill ? 'Till' : 'Paybill')}\n'
              '${isContact ? '' : 'Number: ${merchantNumber.text.trim()}\n'}'
              'Total M-Pesa charge: KSh $baseAmount\n\n'
              'Chatify does not add a transaction commission. Safaricom charges, if applicable, are separate. Continue?',
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialog, false),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: const Text('Send STK Push')),
            ],
          ),
        );
        if (acceptPayment == true && mounted) {
          final messenger = ScaffoldMessenger.of(context);
          messenger.showSnackBar(const SnackBar(
            content: Text('Requesting STK prompt…'),
            duration: Duration(seconds: 2),
          ));
          try {
            final endpoint = storefrontSlug != null && storefrontSlug.isNotEmpty
                ? '/api/storefront/${Uri.encodeComponent(storefrontSlug)}/stk-push'
                : '/api/storefront/by-seller/${Uri.encodeComponent(sellerId)}/stk-push';
            final result = await app.api.call('POST', endpoint, {
              'phone': payerPhone.text.trim(),
              'amount': baseAmount,
              'description': description.text.trim(),
              if (!isContact) 'merchantNumber': merchantNumber.text.trim(),
            });
            if (mounted) {
              final notice = result['notice']?.toString() ??
                  'STK request accepted. The payment remains pending until Safaricom confirms it.';
              messenger.showSnackBar(SnackBar(
                content: Text(
                    '$notice\nAmount: KSh ${result['totalAmount'] ?? baseAmount}'),
                duration: const Duration(seconds: 6),
              ));
            }
          } catch (error) {
            if (mounted) {
              messenger.showSnackBar(SnackBar(
                content: Text(friendlyErrorMessage(error)),
                duration: const Duration(seconds: 6),
              ));
            }
          }
        }
      }
      merchantNumber.dispose();
      accountNumber.dispose();
      paymentAmount.dispose();
      payerPhone.dispose();
      description.dispose();
      return;
    }

    final me =
        app.user?['_id']?.toString() ?? app.user?['id']?.toString() ?? '';
    final participants =
        List<dynamic>.from(widget.conversation['participants'] ?? []);
    final other = participants.whereType<Map>().firstWhere(
        (p) => p['_id']?.toString() != me,
        orElse: () => <String, dynamic>{});
    final payerId = other['_id']?.toString();
    if (payerId == null || payerId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Conversation member details are unavailable.')));
      return;
    }
    final amount = TextEditingController();
    final payerPhone =
        TextEditingController(text: other['phone']?.toString() ?? '');
    final recipientPhone =
        TextEditingController(text: app.user?['phone']?.toString() ?? '');
    final description = TextEditingController();
    final form = GlobalKey<FormState>();
    final submit = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
              title: const Text('Request M-Pesa'),
              content: Form(
                  key: form,
                  child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      TextFormField(
                          controller: amount,
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(labelText: 'Amount (KSh)'),
                          validator: (v) {
                            final value = int.tryParse(v ?? '');
                            return value == null || value < 1 || value > 150000
                                ? 'Enter KSh 1–150,000'
                                : null;
                          }),
                      TextFormField(
                          controller: payerPhone,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                              labelText: 'Sender / Payer M-Pesa Number',
                              hintText: '0712345678 or 254712345678',
                              helperText:
                                  'Defaults to the other participant’s registered number. You can edit it for this request.'),
                          validator: (v) =>
                              normalizeKenyanPhone(v ?? '') == null
                                  ? 'Enter a valid Kenyan M-Pesa number'
                                  : null),
                      TextFormField(
                          controller: recipientPhone,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                              labelText: 'Recipient M-Pesa Number',
                              hintText: '0712345678 or 254712345678',
                              helperText:
                                  'Defaults to your registered number. Editing affects this request only.'),
                          validator: (v) =>
                              normalizeKenyanPhone(v ?? '') == null
                                  ? 'Enter a valid Kenyan M-Pesa number'
                                  : null),
                      TextFormField(
                          controller: description,
                          maxLength: 80,
                          decoration:
                              const InputDecoration(labelText: 'Description'),
                          validator: (v) => v == null || v.trim().isEmpty
                              ? 'Enter a description'
                              : null),
                      const SizedBox(height: 8),
                      const Text(
                        'The selected payer number is the default for the STK prompt and can be changed before payment. STK Push payments settle to the configured business shortcode; this does not send money directly to a personal number.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ]),
                  )),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () {
                      if (form.currentState!.validate()) {
                        Navigator.pop(dialog, true);
                      }
                    },
                    child: const Text('Request'))
              ],
            ));
    if (submit == true && mounted) {
      try {
        final response = await app.api.call('POST', '/api/payments', {
          'payerUserId': payerId,
          'conversationId': widget.conversation['_id'],
          'amount': int.parse(amount.text),
          'recipientPhone': normalizeKenyanPhone(recipientPhone.text)!,
          'payerPhone': normalizeKenyanPhone(payerPhone.text)!,
          'description': description.text.trim()
        });
        final payment = Map<String, dynamic>.from(response['payment']);
        if (mounted) setState(() => payments = mergePayment(payments, payment));
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(friendlyErrorMessage(error))));
        }
      }
    }
    amount.dispose();
    payerPhone.dispose();
    recipientPhone.dispose();
    description.dispose();
  }

  Future<void> payPayment(Map<String, dynamic> payment) async {
    final payerPhone = TextEditingController(
        text: payment['payerPhone']?.toString() ??
            payment['phone']?.toString() ??
            app.user?['phone']?.toString() ??
            '');
    final form = GlobalKey<FormState>();
    final baseAmount = (payment['baseAmount'] as num?)?.toInt() ??
        (payment['amount'] as num?)?.toInt() ??
        0;
    final accepted = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
              title: const Text('Review M-Pesa payment'),
              content: Form(
                key: form,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(
                      'Amount to pay: KSh $baseAmount\nNo Chatify transaction commission is added.',
                      style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: 10),
                  const Text(
                      'This STK payment goes to the configured business shortcode, not directly to a personal recipient. Safaricom charges, if applicable, are separate.',
                      style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: payerPhone,
                    autofocus: true,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Your M-Pesa phone number',
                      hintText: '0712345678 or 254712345678',
                      helperText: 'The STK prompt will be sent to this number.',
                    ),
                    validator: (v) => normalizeKenyanPhone(v ?? '') == null
                        ? 'Enter a valid Kenyan M-Pesa number'
                        : null,
                  ),
                ]),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () {
                      if (form.currentState!.validate()) {
                        Navigator.pop(dialog, true);
                      }
                    },
                    child: const Text('Continue')),
              ],
            ));
    if (accepted != true || !mounted) {
      payerPhone.dispose();
      return;
    }
    try {
      final result = await app.api
          .call('POST', '/api/payments/${payment['paymentId']}/initiate', {
        'phone': normalizeKenyanPhone(payerPhone.text)!,
      });
      final updated = Map<String, dynamic>.from(result['payment']);
      if (mounted) {
        final i = payments.indexWhere(
            (p) => p is Map && p['paymentId'] == updated['paymentId']);
        setState(() {
          if (i >= 0) payments[i] = updated;
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(result['mock'] == true
                ? 'Local demo only: no Safaricom prompt was sent. Configure live Daraja on the API service to send real prompts.'
                : 'Check ${normalizeKenyanPhone(payerPhone.text)} for the M-Pesa prompt. Enter your PIN only in the Safaricom prompt.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    } finally {
      payerPhone.dispose();
    }
  }

  Future<void> refreshPayment(Map<String, dynamic> payment) async {
    try {
      final result =
          await app.api.paymentStatus(payment['paymentId'].toString());
      final updated = Map<String, dynamic>.from(result['payment']);
      final i = payments.indexWhere(
          (p) => p is Map && p['paymentId'] == updated['paymentId']);
      if (mounted && i >= 0) setState(() => payments[i] = updated);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    }
  }

  Future<void> retryPayment(Map<String, dynamic> payment) async {
    try {
      final result = await app.api
          .call('POST', '/api/payments/${payment['paymentId']}/retry', {});
      if (mounted) {
        setState(() => payments = mergePayment(
            payments, Map<String, dynamic>.from(result['payment'])));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    }
  }

  Future<void> closePayment(Map<String, dynamic> payment) async {
    try {
      final result = await app.api
          .call('POST', '/api/payments/${payment['paymentId']}/close', {});
      if (mounted) {
        setState(() => payments = mergePayment(
            payments, Map<String, dynamic>.from(result['payment'])));
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Closed for you. The other person can still see this request.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    }
  }

  Future<void> reopenPayment(Map<String, dynamic> payment) async {
    try {
      final result = await app.api
          .call('POST', '/api/payments/${payment['paymentId']}/reopen', {});
      if (mounted) {
        setState(() {
          payments = mergePayment(
              payments, Map<String, dynamic>.from(result['payment']));
          showClosedPayments = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Request reopened in this conversation.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    }
  }

  Future<void> rejectPayment(Map<String, dynamic> payment) async {
    final isPayer =
        payment['payerId']?.toString() == app.user?['id']?.toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
            isPayer ? 'Reject M-Pesa request?' : 'Withdraw M-Pesa request?'),
        content: const Text(
          'This cancels the request for both people and is only available before an M-Pesa prompt has started. If a prompt was already sent, close it for yourself and cancel it on your phone if it is still open.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Keep request')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(isPayer ? 'Reject request' : 'Withdraw request')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final result = await app.api
          .call('POST', '/api/payments/${payment['paymentId']}/reject', {});
      if (mounted) {
        setState(() => payments = mergePayment(
            payments, Map<String, dynamic>.from(result['payment'])));
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(isPayer
                ? 'Payment request rejected.'
                : 'Payment request withdrawn.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    }
  }

  Future<void> searchMessages(String query) async {
    try {
      final result = await app.api.call('GET',
          '/api/conversations/${widget.conversation['_id']}/messages?q=${Uri.encodeQueryComponent(query)}');
      if (mounted) {
        setState(() => messages =
            mergeMessages([], List<dynamic>.from(result['messages'] ?? [])));
        _scrollToLatestMessage();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    }
  }

  Future<void> sendImageLink() async {
    // Attachments are not covered by the current text-message E2EE protocol.
    // Warn explicitly rather than implying that images have the same protection.
    final acknowledgeRisk = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Image privacy notice'),
        content: const Text(
            'Images and shared image URLs are not end-to-end encrypted yet. The service may be able to access uploaded images or URLs. Do not send sensitive images until attachment encryption is available.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Continue')),
        ],
      ),
    );
    if (!mounted || acknowledgeRisk != true) return;
    final source = await showModalBottomSheet<String>(
        context: context,
        builder: (sheet) => SafeArea(
              child: Wrap(children: [
                ListTile(
                    leading: const Icon(Icons.photo_library_outlined),
                    title: const Text('Choose from device'),
                    onTap: () => Navigator.pop(sheet, 'device')),
                ListTile(
                    leading: const Icon(Icons.link),
                    title: const Text('Share secure image URL'),
                    onTap: () => Navigator.pop(sheet, 'url')),
              ]),
            ));
    if (!mounted || source == null) return;
    try {
      Map<String, dynamic> uploadRequest;
      if (source == 'url') {
        final url = TextEditingController();
        final accepted = await showDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
                    title: const Text('Share an image'),
                    content: TextField(
                        controller: url,
                        keyboardType: TextInputType.url,
                        decoration: const InputDecoration(
                            labelText: 'Secure image URL',
                            hintText: 'https://…')),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dialog, false),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: () => Navigator.pop(dialog, true),
                          child: const Text('Share'))
                    ]));
        if (accepted != true) {
          url.dispose();
          return;
        }
        uploadRequest = {'url': url.text.trim()};
        url.dispose();
      } else {
        final file = await ImagePicker().pickImage(source: ImageSource.gallery);
        if (file == null) return;
        final bytes = await file.readAsBytes();
        if (bytes.length > 10 * 1024 * 1024) {
          throw Exception('Choose an image no larger than 10 MB');
        }
        final name = file.name.toLowerCase();
        final mimeType = name.endsWith('.png')
            ? 'image/png'
            : (name.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
        uploadRequest = {'data': base64Encode(bytes), 'mimeType': mimeType};
      }
      final uploaded = await app.api.call('POST', '/api/media', uploadRequest);
      final sent = await app.api.call(
          'POST', '/api/conversations/${widget.conversation['_id']}/messages', {
        'messageType': 'image',
        'mediaUrl': uploaded['mediaUrl'],
        'expiryType': expiry
      });
      if (mounted) {
        final message = Map<String, dynamic>.from(sent['message']);
        final id = message['_id']?.toString();
        setState(() {
          if (id == null ||
              !messages.any(
                  (item) => item is Map && item['_id']?.toString() == id)) {
            messages.add(message);
          }
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    }
  }

  Future<void> groupOptions() async {
    final members =
        List<dynamic>.from(widget.conversation['participants'] ?? []);
    final isAdmin = List<dynamic>.from(widget.conversation['admins'] ?? [])
        .any((id) => id.toString() == app.user?['id']?.toString());
    await showModalBottomSheet<void>(
        context: context,
        builder: (sheet) => SafeArea(
                child: Wrap(children: [
              Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                      widget.conversation['description']
                                  ?.toString()
                                  .isNotEmpty ==
                              true
                          ? widget.conversation['description'].toString()
                          : '${members.length} members',
                      style: Theme.of(context).textTheme.titleMedium)),
              if (isAdmin)
                ListTile(
                    leading: const Icon(Icons.person_add_alt_1),
                    title: const Text('Add member'),
                    onTap: () async {
                      final email = TextEditingController();
                      try {
                        final chosen = await showDialog<bool>(
                            context: context,
                            builder: (d) => AlertDialog(
                                    title: const Text('Add group member'),
                                    content: TextField(
                                        controller: email,
                                        keyboardType:
                                            TextInputType.emailAddress,
                                        decoration: const InputDecoration(
                                            labelText: 'Member email')),
                                    actions: [
                                      TextButton(
                                          onPressed: () =>
                                              Navigator.pop(d, false),
                                          child: const Text('Cancel')),
                                      FilledButton(
                                          onPressed: () =>
                                              Navigator.pop(d, true),
                                          child: const Text('Add'))
                                    ]));
                        if (chosen != true) return;
                        final found = await app.api.call('GET',
                            '/api/users/search?q=${Uri.encodeQueryComponent(email.text.trim())}');
                        final users = List<dynamic>.from(found['users'] ?? []);
                        final emailValue = email.text.trim().toLowerCase();
                        final matches = users.where((user) =>
                            user is Map &&
                            user['email']?.toString().toLowerCase() ==
                                emailValue);
                        if (matches.isEmpty) {
                          throw Exception('No matching account found');
                        }
                        await app.api.call(
                            'POST',
                            '/api/conversations/${widget.conversation['_id']}/members',
                            {'userId': matches.first['_id']});
                        final d = await app.api.call('GET',
                            '/api/conversations/${widget.conversation['_id']}');
                        if (mounted) {
                          setState(() => widget.conversation.addAll(
                              Map<String, dynamic>.from(d['conversation'])));
                        }
                        if (sheet.mounted) Navigator.pop(sheet);
                      } catch (error) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(friendlyErrorMessage(error))));
                        }
                      } finally {
                        email.dispose();
                      }
                    }),
              ...members.map((raw) {
                final person = Map<String, dynamic>.from(raw);
                final id = (person['_id'] ?? person['id']).toString();
                final admin =
                    List<dynamic>.from(widget.conversation['admins'] ?? [])
                        .any((item) => item.toString() == id);
                return ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text(
                        '${person['name'] ?? 'Member'}${admin ? ' · admin' : ''}'),
                    subtitle: Text(person['email']?.toString() ?? ''),
                    trailing: isAdmin && id != app.user?['id']?.toString()
                        ? PopupMenuButton<String>(
                            onSelected: (action) async {
                              try {
                                if (action == 'remove') {
                                  await app.api.call('DELETE',
                                      '/api/conversations/${widget.conversation['_id']}/members/$id');
                                } else if (admin) {
                                  await app.api.call('DELETE',
                                      '/api/conversations/${widget.conversation['_id']}/admins/$id');
                                } else {
                                  await app.api.call(
                                      'POST',
                                      '/api/conversations/${widget.conversation['_id']}/admins/$id',
                                      {});
                                }
                                final d = await app.api.call('GET',
                                    '/api/conversations/${widget.conversation['_id']}');
                                if (mounted) {
                                  setState(() => widget.conversation.addAll(
                                      Map<String, dynamic>.from(
                                          d['conversation'])));
                                }
                              } catch (error) {
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                          content: Text(
                                              friendlyErrorMessage(error))));
                                }
                              }
                            },
                            itemBuilder: (_) => [
                                  PopupMenuItem(
                                      value: admin ? 'demote' : 'promote',
                                      child: Text(admin
                                          ? 'Remove admin'
                                          : 'Make admin')),
                                  const PopupMenuItem(
                                      value: 'remove',
                                      child: Text('Remove member'))
                                ])
                        : null);
              }),
              if (!isAdmin ||
                  List<dynamic>.from(widget.conversation['admins'] ?? [])
                          .length >
                      1)
                ListTile(
                    leading: const Icon(Icons.exit_to_app),
                    title: const Text('Leave group'),
                    onTap: () async {
                      try {
                        await app.api.call(
                            'POST',
                            '/api/conversations/${widget.conversation['_id']}/leave',
                            {});
                        if (mounted && sheet.mounted) {
                          Navigator.pop(sheet);
                          Navigator.pop(context);
                        }
                      } catch (error) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(friendlyErrorMessage(error))));
                        }
                      }
                    })
            ])));
  }

  Future<void> downloadImage(String url) async {
    if (url.trim().isEmpty) return;
    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      Uint8List? bytes;
      var mime = 'image/jpeg';

      if (url.startsWith('data:image/')) {
        final comma = url.indexOf(',');
        if (comma < 0) throw const FormatException('Invalid image data.');
        mime = url.substring(5, comma).split(';').first.toLowerCase();
        bytes = Uint8List.fromList(base64Decode(url.substring(comma + 1)));
      } else {
        final uri = Uri.parse(url);
        if (uri.scheme != 'https' && uri.scheme != 'http') {
          throw Exception('This image URL cannot be downloaded safely.');
        }

        final path = uri.path.toLowerCase();
        final guessedExtension = path.endsWith('.png')
            ? 'png'
            : path.endsWith('.webp')
                ? 'webp'
                : path.endsWith('.gif')
                    ? 'gif'
                    : path.endsWith('.heic')
                        ? 'heic'
                        : 'jpg';

        // Browsers ignore the download attribute for many cross-origin URLs.
        // Cloudinary supports fl_attachment, which makes the original asset
        // respond with Content-Disposition: attachment so the browser saves it.
        if (kIsWeb) {
          var downloadUri = uri;
          if (uri.host.toLowerCase() == 'res.cloudinary.com' &&
              uri.path.contains('/image/upload/') &&
              !uri.path.contains('/image/upload/fl_attachment/')) {
            downloadUri = uri.replace(
              path: uri.path.replaceFirst(
                '/image/upload/',
                '/image/upload/fl_attachment/',
              ),
            );
          }

          await FileSaver.instance.downloadLink(
            link: LinkDetails(link: downloadUri.toString()),
            name: 'chatify_image_$timestamp.$guessedExtension',
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'Image download requested. Check your browser downloads.'),
            ));
          }
          return;
        }

        final response = await http.get(uri).timeout(
              const Duration(seconds: 45),
            );
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw Exception(
              'Image download failed (HTTP ${response.statusCode}).');
        }
        bytes = response.bodyBytes;
        mime = (response.headers['content-type'] ?? '')
            .split(';')
            .first
            .toLowerCase();
        if (!mime.startsWith('image/')) {
          mime = guessedExtension == 'png'
              ? 'image/png'
              : guessedExtension == 'webp'
                  ? 'image/webp'
                  : guessedExtension == 'gif'
                      ? 'image/gif'
                      : 'image/jpeg';
        }
      }

      final extension = mime.contains('png')
          ? 'png'
          : mime.contains('webp')
              ? 'webp'
              : mime.contains('gif')
                  ? 'gif'
                  : mime.contains('heic')
                      ? 'heic'
                      : mime.contains('svg')
                          ? 'svg'
                          : 'jpg';
      final saverMime = extension == 'png'
          ? MimeType.png
          : extension == 'webp'
              ? MimeType.webp
              : extension == 'gif'
                  ? MimeType.gif
                  : extension == 'heic'
                      ? MimeType.heic
                      : extension == 'svg'
                          ? MimeType.svg
                          : MimeType.jpeg;

      if (bytes.isEmpty) {
        throw Exception('The image file is empty.');
      }

      // Save the original response bytes directly. Never resize, recompress,
      // decode or re-encode the image during download.
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS) &&
          extension != 'svg') {
        await FileSaver.instance.saveToGallery(
          name: 'chatify_image_$timestamp',
          bytes: bytes,
          fileExtension: extension,
          mimeType: saverMime,
        );
      } else {
        await FileSaver.instance.saveFile(
          name: 'chatify_image_$timestamp',
          bytes: bytes,
          fileExtension: extension,
          mimeType: saverMime,
        );
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Image saved in its original quality.'),
        ));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  'Could not download image: ${friendlyErrorMessage(error)}')),
        );
      }
    }
  }

  Widget renderImage(String url) {
    Widget image;
    if (url.startsWith('data:image/')) {
      try {
        image = Image.memory(
          base64Decode(url.substring(url.indexOf(',') + 1)),
          width: 220,
          fit: BoxFit.contain,
        );
      } catch (_) {
        return const Text('Image unavailable');
      }
    } else {
      image = OfflineCachedImage(
        url,
        width: 220,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const Text('Image unavailable'),
      );
    }

    return Stack(
      alignment: Alignment.topRight,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: image,
        ),
        Padding(
          padding: const EdgeInsets.all(6),
          child: Material(
            color: const Color(0xE6172033),
            borderRadius: BorderRadius.circular(24),
            child: IconButton(
              tooltip: 'Download original image',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 38, height: 38),
              padding: EdgeInsets.zero,
              color: Colors.white,
              icon: const Icon(Icons.download_rounded, size: 20),
              onPressed: () => downloadImage(url),
            ),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    socket?.off('call:incoming', _handleIncomingCall);
    app.removeListener(_syncPresence);
    _typingTimer?.cancel();
    _remoteTypingTimer?.cancel();
    if (_isTyping) socket?.emit('typing:stop', widget.conversation['_id']);
    socket?.dispose();
    _messagesScrollController.dispose();
    input.dispose();
    searchInput.dispose();
    super.dispose();
  }

  // Scan newest-first and stop when a meaningful suggestion is found.
  Future<void> _scanRecentMessagesForMemory(
      List<dynamic> sourceMessages) async {
    final recent = sourceMessages.whereType<Map>().toList().reversed.take(12);
    for (final raw in recent) {
      if (await _detectMemoryForMessage(Map<String, dynamic>.from(raw))) return;
    }
  }

  String? _memoryPersonNameForMessage(Map<String, dynamic> message) {
    final senderId = _participantId(message['senderId']);
    final currentId = app.user?['id']?.toString() ?? '';
    if (senderId.isEmpty || senderId == currentId) return null;
    for (final participant
        in List<dynamic>.from(widget.conversation['participants'] ?? [])) {
      if (participant is Map && _participantId(participant) == senderId) {
        final name = participant['name']?.toString().trim() ?? '';
        if (name.isNotEmpty) return name;
      }
    }
    return null;
  }

  Future<bool> _detectMemoryForMessage(Map<String, dynamic> message) async {
    // Encrypted text is decrypted on this device first; candidate extraction stays local.
    if (message['messageType'] != 'text' ||
        message['deletedAt'] != null ||
        message['expiredAt'] != null ||
        message['text'] is! String) {
      return false;
    }
    final text = (message['text'] as String).trim();
    final id = message['_id']?.toString();
    if (text.isEmpty ||
        id == null ||
        id.isEmpty ||
        _checkedMemoryMessageIds.contains(id) ||
        _dismissedMemoryMessageIds.contains(id) ||
        _savedMemoryMessageIds.contains(id)) {
      return false;
    }
    _checkedMemoryMessageIds.add(id);
    try {
      // Load the user's saved cards before suggesting anything from history.
      // This survives app restarts and prevents an already-saved source message
      // from repeatedly appearing as a new suggestion on another device.
      if (!_savedMemoryMessageIdsLoaded) {
        final saved = List<dynamic>.from(
            (await app.api.call('GET', '/api/memories'))['memories'] ?? []);
        for (final item in saved) {
          if (item is Map && item['sourceMessageId'] != null) {
            _savedMemoryMessageIds.add(item['sourceMessageId'].toString());
          }
        }
        _savedMemoryMessageIdsLoaded = true;
      }
      if (_savedMemoryMessageIds.contains(id)) return false;
      // Do not upload plaintext from an end-to-end encrypted message to the API.
      // Attribution is attached for display here and re-derived by the server when saved.
      final personName = _memoryPersonNameForMessage(message);
      final candidates = extractMemoryCandidatesLocally(text)
          .map((item) => <String, dynamic>{
                ...item,
                if (personName != null) 'personName': personName,
              })
          .toList();
      if (!mounted || candidates.isEmpty) return false;
      // Persist the one-time suggestion claim across app restarts and devices. A deleted card keeps its tombstone, so the source can never be suggested again.
      final seen = await app.api.call('POST', '/api/memories/seen', {
        'conversationId': widget.conversation['_id'],
        'sourceMessageId': id,
      });
      if (seen['alreadySeen'] == true || !mounted) return false;
      // The user must approve the suggestion; detection itself never saves data.
      setState(() {
        memorySuggestions = candidates;
        memorySuggestionSourceId = id;
      });
      return true;
    } catch (_) {
      // Memory detection is optional and must never interrupt normal messaging.
      return false;
    }
  }

  void _dismissMemorySuggestions() {
    final id = memorySuggestionSourceId;
    if (id != null) _dismissedMemoryMessageIds.add(id);
    if (!mounted) return;
    setState(() {
      memorySuggestions = [];
      memorySuggestionSourceId = null;
    });
  }

  Future<void> _saveMemorySuggestion(Map<String, dynamic> candidate) async {
    final sourceId = memorySuggestionSourceId;
    if (sourceId == null || savingMemorySuggestion) return;
    setState(() => savingMemorySuggestion = true);
    try {
      final savedResult = await app.api.call('POST', '/api/memories', {
        ...candidate,
        'conversationId': widget.conversation['_id'],
        'sourceMessageId': sourceId,
      });
      if (!mounted) return;
      _savedMemoryMessageIds.add(sourceId);
      setState(() {
        memorySuggestions.remove(candidate);
        if (memorySuggestions.isEmpty) memorySuggestionSourceId = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(savedResult['alreadySaved'] == true
              ? 'This Memory Card was already saved.'
              : 'Memory saved to your Memory Cards.')));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text('Could not save memory: ${friendlyErrorMessage(error)}')));
      }
    } finally {
      if (mounted) setState(() => savingMemorySuggestion = false);
    }
  }

  Future<void> extractMemory() async {
    try {
      final eligibleSources = messages
          .whereType<Map>()
          .where((item) =>
              item['expiredAt'] == null &&
              item['messageType'] == 'text' &&
              item['text'] is String &&
              (item['text'] as String).trim().isNotEmpty)
          .toList();
      final source = input.text.trim().isNotEmpty || eligibleSources.isEmpty
          ? null
          : eligibleSources.last;
      final sourceText = input.text.trim().isNotEmpty
          ? input.text.trim()
          : source?['text']?.toString() ?? '';
      if (sourceText.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Send a message before extracting a memory.')));
        return;
      }
      final result = await app.api
          .call('POST', '/api/memories/extract', {'text': sourceText});
      final candidates = List<dynamic>.from(result['candidates'] ?? []);
      if (!mounted) return;
      if (candidates.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No memory candidate found.')));
        return;
      }
      final selected = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Save a memory'),
          content: SizedBox(
            width: 420,
            child: ListView(
              shrinkWrap: true,
              children: candidates.map((raw) {
                final item = Map<String, dynamic>.from(raw);
                return ListTile(
                  leading: const Icon(Icons.auto_awesome),
                  title: Text(item['title']?.toString() ?? 'Memory'),
                  subtitle: Text(item['description']?.toString() ?? ''),
                  onTap: () => Navigator.pop(dialog, item),
                );
              }).toList(),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Cancel'))
          ],
        ),
      );
      if (selected == null) return;
      await app.api.call('POST', '/api/memories', {
        ...selected,
        'conversationId': widget.conversation['_id'],
        if (source != null && source['_id'] != null)
          'sourceMessageId': source['_id'],
      });
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Memory saved')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    }
  }

  Future<void> reactTo(String messageId, String emoji) async {
    try {
      final result = await app.api
          .call('POST', '/api/messages/$messageId/reactions', {'emoji': emoji});
      final updated = Map<String, dynamic>.from(result['message']);
      final index = messages.indexWhere(
          (item) => item is Map && item['_id']?.toString() == messageId);
      if (index >= 0 && mounted) setState(() => messages[index] = updated);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    }
  }

  Future<void> deleteMessage(Map<String, dynamic> message) async {
    final id = message['_id']?.toString();
    if (id == null || id.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete this message?'),
        content: const Text(
            'This removes the message for everyone in the conversation. This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Delete for everyone')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final result = await app.api.call('DELETE', '/api/messages/$id', {});
      final updated = Map<String, dynamic>.from(result['message']);
      final index = messages
          .indexWhere((item) => item is Map && item['_id']?.toString() == id);
      if (index >= 0 && mounted) setState(() => messages[index] = updated);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Message deleted for everyone.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    }
  }

  Future<void> swipeDeleteMessage(Map<String, dynamic> message) async {
    final id = message['_id']?.toString();
    if (id == null || id.isEmpty) return;
    final mine = message['senderId']?.toString() == app.user?['id']?.toString();
    final pending = message['pending'] == true || id.startsWith('local_');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(pending
            ? 'Discard queued message?'
            : (mine
                ? 'Delete message for everyone?'
                : 'Remove message for you?')),
        content: Text(pending
            ? 'This encrypted message has not been sent yet. Discard it from the secure outgoing queue?'
            : mine
                ? 'This removes the message content for everyone in the conversation.'
                : 'This hides the message only from your own chat history. Other participants keep their copies.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (pending) {
      try {
        final conversationId = widget.conversation['_id'].toString();
        final mutationId = message['clientMutationId']?.toString() ??
            id.replaceFirst('local_', '');
        await app.api
            .removeOutgoingMessageFromOutbox(conversationId, mutationId);
        if (!mounted) return;
        setState(() => messages.removeWhere(
            (item) => item is Map && item['_id']?.toString() == id));
        unawaited(_persistConversationMessages());
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Queued message discarded.')));
      } catch (error) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(
                  'Could not discard queued message: ${friendlyErrorMessage(error)}')));
      }
      return;
    }
    try {
      final result = await app.api
          .call('DELETE', '/api/messages/$id' + (mine ? '' : '?scope=me'), {});
      if (!mounted) return;
      setState(() {
        if (mine && result['message'] is Map) {
          final at = messages.indexWhere(
              (item) => item is Map && item['_id']?.toString() == id);
          if (at >= 0)
            messages[at] = Map<String, dynamic>.from(result['message']);
        } else {
          messages.removeWhere(
              (item) => item is Map && item['_id']?.toString() == id);
        }
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Could not delete message: ${friendlyErrorMessage(error)}')));
      await load();
    }
  }

  Future<void> showMessageActions(Map<String, dynamic> message) async {
    final mine = message['senderId']?.toString() == app.user?['id']?.toString();
    final deleted =
        message['deletedAt'] != null || message['expiredAt'] != null;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Wrap(
          children: [
            if (!deleted) ...[
              ListTile(
                  leading: const Icon(Icons.reply),
                  title: const Text('Reply'),
                  onTap: () => Navigator.pop(sheet, 'reply')),
              ListTile(
                  leading: const Text('❤️', style: TextStyle(fontSize: 22)),
                  title: const Text('React with ❤️'),
                  onTap: () => Navigator.pop(sheet, '❤️')),
              ListTile(
                  leading: const Text('👍', style: TextStyle(fontSize: 22)),
                  title: const Text('React with 👍'),
                  onTap: () => Navigator.pop(sheet, '👍')),
              ListTile(
                  leading: const Text('😂', style: TextStyle(fontSize: 22)),
                  title: const Text('React with 😂'),
                  onTap: () => Navigator.pop(sheet, '😂')),
            ],
            if (mine && !deleted)
              ListTile(
                  leading: const Icon(Icons.delete_outline, color: Colors.red),
                  title: const Text('Delete for everyone'),
                  onTap: () => Navigator.pop(sheet, 'delete')),
          ],
        ),
      ),
    );
    if (action == null) return;
    if (action == 'reply') {
      setState(() => reply = message['_id']?.toString());
    } else if (action == 'delete') {
      await deleteMessage(message);
    } else if (message['_id'] != null) {
      await reactTo(message['_id'].toString(), action);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Direct chats show the other participant's real name above their presence status.
    // Group chats keep using the configured group title.
    final title = widget.conversation['type'] == 'group'
        ? (widget.conversation['title'] ?? 'Group').toString()
        : (_directPeerName() ?? 'Chat');
    final currentUserId = app.user?['id']?.toString();
    final closedPaymentCount = payments.where((item) {
      if (item is! Map) return false;
      return List<dynamic>.from(item['dismissedBy'] ?? [])
          .any((id) => id.toString() == currentUserId);
    }).length;
    final visiblePayments = payments.where((item) {
      if (item is! Map) return false;
      final dismissedBy = List<dynamic>.from(item['dismissedBy'] ?? []);
      final isClosedForMe =
          dismissedBy.any((id) => id.toString() == currentUserId);
      return showClosedPayments || !isClosedForMe;
    }).toList();
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 76,
        titleSpacing: 4,
        title: searching
            ? TextField(
                controller: searchInput,
                autofocus: true,
                onChanged: searchMessages,
                decoration: const InputDecoration(
                    hintText: 'Search this chat', border: InputBorder.none))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    softWrap: true,
                    overflow: TextOverflow.clip,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          height: 1.12,
                        ),
                  ),
                  if (widget.conversation['type'] == 'direct')
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: onlineIds.isNotEmpty
                                  ? Colors.green
                                  : Theme.of(context).colorScheme.outline,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              onlineIds.isNotEmpty
                                  ? 'Online'
                                  : (_directPeerLastSeenLabel() ?? 'Offline'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
        actions: [
          if (widget.conversation['type'] == 'direct') ...[
            IconButton(
              onPressed: () => _startCall('audio'),
              tooltip: 'Voice call',
              icon: const Icon(Icons.call_outlined),
            ),
            IconButton(
              onPressed: () => _startCall('video'),
              tooltip: 'Video call',
              icon: const Icon(Icons.video_call_outlined),
            ),
          ],
          PopupMenuButton<String>(
            tooltip: 'More chat actions',
            onSelected: (action) {
              switch (action) {
                case 'payment':
                  requestMpesa();
                  break;
                case 'search':
                  setState(() {
                    searching = !searching;
                    if (!searching) {
                      searchInput.clear();
                      load();
                    }
                  });
                  break;
                case 'group':
                  groupOptions();
                  break;
                case 'memory':
                  extractMemory();
                  break;
              }
            },
            itemBuilder: (context) => [
              if (widget.conversation['type'] == 'direct')
                const PopupMenuItem(
                  value: 'payment',
                  child: ListTile(
                    leading: Icon(Icons.payments_outlined),
                    title: Text('Request M-Pesa'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              PopupMenuItem(
                value: 'search',
                child: ListTile(
                  leading: Icon(searching ? Icons.close : Icons.search),
                  title: Text(searching ? 'Close search' : 'Search messages'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              if (widget.conversation['type'] == 'group')
                const PopupMenuItem(
                  value: 'group',
                  child: ListTile(
                    leading: Icon(Icons.group_outlined),
                    title: Text('Group details'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              const PopupMenuItem(
                value: 'memory',
                child: ListTile(
                  leading: Icon(Icons.auto_awesome),
                  title: Text('Save memory'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
      body: Column(children: [
        if (showingOfflineData || app.api.offlineDataMode)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: const Row(children: [
              Icon(Icons.cloud_off_outlined, size: 18),
              SizedBox(width: 8),
              Expanded(
                  child: Text(
                'Offline mode — showing saved messages. Connect to send and sync new changes.',
                style: TextStyle(fontSize: 12),
              )),
            ]),
          ),
        if (closedPaymentCount > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () =>
                  setState(() => showClosedPayments = !showClosedPayments),
              icon: Icon(showClosedPayments
                  ? Icons.visibility_off_outlined
                  : Icons.history),
              label: Text(showClosedPayments
                  ? 'Hide closed requests'
                  : 'Show closed requests ($closedPaymentCount)'),
            ),
          ),
        if (visiblePayments.isNotEmpty)
          SizedBox(
              height: visiblePayments.length > 2 ? 220 : null,
              child: ListView.builder(
                  shrinkWrap: visiblePayments.length <= 2,
                  itemCount: visiblePayments.length,
                  itemBuilder: (_, index) {
                    final payment =
                        Map<String, dynamic>.from(visiblePayments[index]);
                    final isPayer =
                        payment['payerId']?.toString() == currentUserId;
                    final isClosedForMe =
                        List<dynamic>.from(payment['dismissedBy'] ?? [])
                            .any((id) => id.toString() == currentUserId);
                    return PaymentCard(
                        payment: payment,
                        currentUserId: currentUserId,
                        onPay: isClosedForMe ? null : () => payPayment(payment),
                        onRetry:
                            isClosedForMe ? null : () => retryPayment(payment),
                        onClose:
                            isClosedForMe ? null : () => closePayment(payment),
                        onReject:
                            isClosedForMe ? null : () => rejectPayment(payment),
                        onReopen:
                            isClosedForMe ? () => reopenPayment(payment) : null,
                        rejectLabel:
                            isPayer ? 'Reject request' : 'Withdraw request',
                        onRefresh: () => refreshPayment(payment));
                  })),
        if (widget.conversation['type'] == 'direct')
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: requestMpesa,
                icon: const Icon(Icons.payments_outlined),
                label: const Text('Request M-Pesa'),
              ),
            ),
          ),
        if (typingUser != null)
          const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Someone is typing…')),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : loadError != null
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(loadError!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      AsyncActionButton(
                          label: 'Retry', icon: Icons.refresh, onPressed: load)
                    ]))
                  : messages.isEmpty
                      ? const Empty(
                          icon: Icons.chat_bubble_outline,
                          title: 'Start the conversation',
                          subtitle: 'Send the first message.')
                      : ListView.builder(
                          controller: _messagesScrollController,
                          padding: const EdgeInsets.all(12),
                          itemCount: messages.length,
                          itemBuilder: (_, i) {
                            final message =
                                Map<String, dynamic>.from(messages[i]);
                            final mine = message['senderId']?.toString() ==
                                app.user?['id']?.toString();
                            final text = message['deletedAt'] != null
                                ? 'This message was deleted.'
                                : message['expiredAt'] != null
                                    ? 'This message has expired.'
                                    : (message['text'] ?? '[media]').toString();
                            return Dismissible(
                              key: ValueKey('message-swipe-${message['_id']}'),
                              direction: (message['deletedAt'] != null ||
                                      message['expiredAt'] != null ||
                                      !_useSwipeToDelete(context))
                                  ? DismissDirection.none
                                  : DismissDirection.startToEnd,
                              background: Container(
                                alignment: Alignment.centerLeft,
                                padding: const EdgeInsets.only(left: 20),
                                margin: const EdgeInsets.only(bottom: 8),
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .errorContainer,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Icon(Icons.delete_outline,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onErrorContainer),
                              ),
                              confirmDismiss: (_) async =>
                                  await showDialog<bool>(
                                    context: context,
                                    builder: (dialog) => AlertDialog(
                                      title: Text(mine
                                          ? 'Delete message for everyone?'
                                          : 'Remove message for you?'),
                                      content: Text(mine
                                          ? 'The message content will be removed for everyone.'
                                          : 'The message will be hidden only from your own chat history.'),
                                      actions: [
                                        TextButton(
                                            onPressed: () =>
                                                Navigator.pop(dialog, false),
                                            child: const Text('Cancel')),
                                        FilledButton(
                                            onPressed: () =>
                                                Navigator.pop(dialog, true),
                                            child: const Text('Delete')),
                                      ],
                                    ),
                                  ) ??
                                  false,
                              onDismissed: (_) => swipeDeleteMessage(message),
                              child: GestureDetector(
                                onLongPress: () => showMessageActions(message),
                                child: Row(
                                  mainAxisAlignment: mine
                                      ? MainAxisAlignment.end
                                      : MainAxisAlignment.start,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    if (!_useSwipeToDelete(context) &&
                                        !mine &&
                                        message['deletedAt'] == null &&
                                        message['expiredAt'] == null)
                                      IconButton(
                                        tooltip: 'Remove message for me',
                                        icon: const Icon(Icons.delete_outline,
                                            size: 19),
                                        onPressed: () =>
                                            swipeDeleteMessage(message),
                                      ),
                                    Flexible(
                                      child: Container(
                                        // Keep bubbles content-sized and aligned like a
                                        // modern messenger; long messages wrap instead of
                                        // stretching across the phone screen.
                                        constraints: BoxConstraints(
                                          maxWidth: (MediaQuery.sizeOf(context)
                                                      .width *
                                                  0.62)
                                              .clamp(180.0, 520.0)
                                              .toDouble(),
                                        ),
                                        margin:
                                            const EdgeInsets.only(bottom: 8),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 13, vertical: 10),
                                        decoration: BoxDecoration(
                                          // Strongly distinct, high-contrast colors make
                                          // sent and received messages easy to scan.
                                          color: mine
                                              ? const Color(0xFF087F8C)
                                              : const Color(0xFFFFFFFF),
                                          borderRadius: BorderRadius.only(
                                            topLeft: const Radius.circular(18),
                                            topRight: const Radius.circular(18),
                                            bottomLeft:
                                                Radius.circular(mine ? 18 : 5),
                                            bottomRight:
                                                Radius.circular(mine ? 5 : 18),
                                          ),
                                          border: Border.all(
                                            color: mine
                                                ? const Color(0xFF065F68)
                                                : const Color(0xFFDCE4EE),
                                          ),
                                        ),
                                        child: DefaultTextStyle.merge(
                                          style: TextStyle(
                                            color: mine
                                                ? Colors.white
                                                : const Color(0xFF243B53),
                                          ),
                                          child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                // A reply keeps only the original message ID in storage.
                                                // Resolve it against the current conversation so deleted,
                                                // expired, or unavailable originals never break rendering.
                                                if (message['replyTo'] != null)
                                                  Builder(builder: (context) {
                                                    final original =
                                                        findReplyTarget(
                                                            messages,
                                                            message['replyTo']);
                                                    // A non-null empty map keeps preview rendering null-safe
                                                    // while the unavailable flag preserves deleted-message semantics.
                                                    final originalMap =
                                                        original ??
                                                            <String, dynamic>{};
                                                    final unavailable =
                                                        original == null ||
                                                            originalMap[
                                                                    'deletedAt'] !=
                                                                null ||
                                                            originalMap[
                                                                    'expiredAt'] !=
                                                                null;
                                                    final originalSender =
                                                        originalMap['senderId']
                                                                    ?.toString() ==
                                                                app.user?['id']
                                                                    ?.toString()
                                                            ? 'You'
                                                            : 'Message';
                                                    final preview = unavailable
                                                        ? 'Original message unavailable'
                                                        : (originalMap[
                                                                    'text'] ??
                                                                '[media]')
                                                            .toString();
                                                    return Container(
                                                      width: double.infinity,
                                                      margin:
                                                          const EdgeInsets.only(
                                                              bottom: 7),
                                                      padding:
                                                          const EdgeInsets.all(
                                                              8),
                                                      decoration: BoxDecoration(
                                                        color: mine
                                                            ? const Color(
                                                                0x33404040)
                                                            : const Color(
                                                                0xFFDDF5F2),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(8),
                                                        border: Border(
                                                            left: BorderSide(
                                                          color: mine
                                                              ? Colors.white70
                                                              : const Color(
                                                                  0xFF087F8C),
                                                          width: 3,
                                                        )),
                                                      ),
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Text(
                                                              'Replying to $originalSender',
                                                              style: TextStyle(
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700,
                                                                  fontSize: 11,
                                                                  color: mine
                                                                      ? Colors
                                                                          .white
                                                                      : const Color(
                                                                          0xFF087F8C))),
                                                          Text(preview,
                                                              maxLines: 2,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: TextStyle(
                                                                  fontSize: 12,
                                                                  color: mine
                                                                      ? Colors
                                                                          .white
                                                                      : const Color(
                                                                          0xFF39445A))),
                                                        ],
                                                      ),
                                                    );
                                                  }),
                                                if (mine &&
                                                    message['deletedAt'] ==
                                                        null &&
                                                    message['expiredAt'] ==
                                                        null)
                                                  Align(
                                                    widthFactor: 1,
                                                    alignment:
                                                        Alignment.centerRight,
                                                    child:
                                                        PopupMenuButton<String>(
                                                      tooltip:
                                                          'Message options',
                                                      padding: EdgeInsets.zero,
                                                      constraints:
                                                          const BoxConstraints(
                                                        minWidth: 44,
                                                        minHeight: 44,
                                                      ),
                                                      iconSize: 20,
                                                      icon: Icon(
                                                        Icons.more_horiz,
                                                        color: mine
                                                            ? Colors.white
                                                            : const Color(
                                                                0xFF52627A),
                                                      ),
                                                      onSelected: (action) {
                                                        if (action ==
                                                            'delete') {
                                                          deleteMessage(
                                                              message);
                                                        }
                                                      },
                                                      itemBuilder: (_) =>
                                                          const [
                                                        PopupMenuItem<String>(
                                                          value: 'delete',
                                                          child: Row(
                                                            children: [
                                                              Icon(
                                                                Icons
                                                                    .delete_outline,
                                                                color: Color(
                                                                    0xFFDC2626),
                                                                size: 20,
                                                              ),
                                                              SizedBox(
                                                                  width: 10),
                                                              Text(
                                                                  'Delete for everyone'),
                                                            ],
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                if (message['deletedAt'] == null &&
                                                    message['expiredAt'] ==
                                                        null &&
                                                    message['messageType'] ==
                                                        'image' &&
                                                    message['mediaUrl'] != null)
                                                  renderImage(
                                                      message['mediaUrl']
                                                          .toString())
                                                else
                                                  _renderMessageText(text,
                                                      message['mentions']),
                                                if (message['pending'] ==
                                                    true) ...[
                                                  const Text(
                                                      'Waiting to send · saved securely',
                                                      style: TextStyle(
                                                          fontSize: 11,
                                                          fontStyle: FontStyle
                                                              .italic)),
                                                  TextButton.icon(
                                                    onPressed:
                                                        _flushOutgoingMessages,
                                                    icon: const Icon(
                                                        Icons.refresh,
                                                        size: 14),
                                                    label:
                                                        const Text('Retry now'),
                                                    style: TextButton.styleFrom(
                                                        padding:
                                                            EdgeInsets.zero,
                                                        minimumSize:
                                                            const Size(0, 28),
                                                        tapTargetSize:
                                                            MaterialTapTargetSize
                                                                .shrinkWrap),
                                                  ),
                                                ],
                                                if (message[
                                                            'deletedAt'] ==
                                                        null &&
                                                    message['reactions']
                                                        is List &&
                                                    (message['reactions']
                                                            as List)
                                                        .isNotEmpty)
                                                  Text((message['reactions']
                                                          as List)
                                                      .map((r) => r['emoji'])
                                                      .join(' ')),
                                                if (mine &&
                                                    message['deliveredTo']
                                                        is List &&
                                                    (message['deliveredTo']
                                                                as List)
                                                            .length >
                                                        1)
                                                  Text(
                                                      message['readBy']
                                                                  is List &&
                                                              (message['readBy']
                                                                          as List)
                                                                      .length >
                                                                  1
                                                          ? 'Read'
                                                          : 'Delivered',
                                                      style: const TextStyle(
                                                          fontSize: 10))
                                              ]),
                                        ),
                                      ),
                                    ),
                                    if (!_useSwipeToDelete(context) &&
                                        mine &&
                                        message['deletedAt'] == null &&
                                        message['expiredAt'] == null)
                                      IconButton(
                                        tooltip: 'Delete message for everyone',
                                        icon: const Icon(Icons.delete_outline,
                                            size: 19),
                                        onPressed: () =>
                                            swipeDeleteMessage(message),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
        ),
        if (memorySuggestions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
            child: Card(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.auto_awesome, size: 18),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Chatify noticed something worth remembering',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Not now',
                          visualDensity: VisualDensity.compact,
                          onPressed: savingMemorySuggestion
                              ? null
                              : _dismissMemorySuggestions,
                          icon: const Icon(Icons.close, size: 18),
                        ),
                      ],
                    ),
                    for (final suggestion in memorySuggestions)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                      suggestion['title']?.toString() ??
                                          'Memory',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600)),
                                  if ((suggestion['personName']?.toString() ??
                                          '')
                                      .trim()
                                      .isNotEmpty)
                                    Text(
                                      'About ${suggestion['personName']}',
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600),
                                    ),
                                  Text(suggestion['description']?.toString() ??
                                      ''),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: savingMemorySuggestion
                                  ? null
                                  : () => _saveMemorySuggestion(suggestion),
                              child: savingMemorySuggestion
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2))
                                  : const Text('Save'),
                            ),
                          ],
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: savingMemorySuggestion
                            ? null
                            : _dismissMemorySuggestions,
                        child: const Text('Not now'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        // Keep the selected original visible while composing so users can verify
        // exactly which message their reply will reference, and allow cancellation.
        if (reply != null)
          Builder(builder: (context) {
            final original = findReplyTarget(messages, reply);
            // The fallback map lets the composer preview safely handle a missing or expired target.
            final originalMap = original ?? <String, dynamic>{};
            final originalDeleted = original == null ||
                originalMap['deletedAt'] != null ||
                originalMap['expiredAt'] != null;
            final originalSender = originalMap['senderId']?.toString() ==
                    app.user?['id']?.toString()
                ? 'You'
                : 'Message';
            final originalText = originalDeleted
                ? 'Original message unavailable'
                : (originalMap['text'] ?? '[media]').toString();
            return Container(
              margin: const EdgeInsets.fromLTRB(12, 6, 12, 2),
              padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
              decoration: BoxDecoration(
                color: const Color(0xFFDDF5F2),
                border: const Border(
                    left: BorderSide(color: Color(0xFF087F8C), width: 3)),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(children: [
                const Icon(Icons.reply, color: Color(0xFF087F8C), size: 19),
                const SizedBox(width: 8),
                Expanded(
                    child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Replying to $originalSender',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                            color: Color(0xFF087F8C))),
                    Text(originalText,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF39445A))),
                  ],
                )),
                IconButton(
                  tooltip: 'Cancel reply',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => reply = null),
                  icon: const Icon(Icons.close, size: 18),
                ),
              ]),
            );
          }),
        if (_mentionSuggestions.isNotEmpty)
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: math.min(6, _mentionSuggestions.length) * 56.0,
            ),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _mentionSuggestions.length,
              itemBuilder: (context, index) {
                final person = _mentionSuggestions[index];
                final identifier = _mentionDisambiguator(
                  person,
                  List<dynamic>.from(
                      widget.conversation['participants'] ?? const []),
                );
                return ListTile(
                  dense: true,
                  selected: index == _mentionActiveIndex,
                  leading: const Icon(Icons.alternate_email, size: 18),
                  title: Text(person['name']?.toString() ?? 'Chat member'),
                  subtitle: identifier.isEmpty ? null : Text(identifier),
                  onTap: () => _selectMention(person),
                );
              },
            ),
          ),
        SafeArea(
            child: Row(children: [
          IconButton(
              onPressed: _chooseMention,
              tooltip: 'Mention a chat member',
              icon: const Icon(Icons.alternate_email)),
          IconButton(
              onPressed: sendImageLink,
              tooltip: 'Share image URL',
              icon: const Icon(Icons.image_outlined)),
          PopupMenuButton<String>(
            onSelected: (value) => setState(() => expiry = value),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'NONE', child: Text('Permanent')),
              PopupMenuItem(value: 'AFTER_READ', child: Text('After read')),
              PopupMenuItem(value: 'AFTER_TIME', child: Text('After 1 hour')),
              PopupMenuItem(value: 'AFTER_REPLY', child: Text('After reply')),
            ],
          ),
          Expanded(
              child: Focus(
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;

              final key = event.logicalKey;
              if (_mentionSuggestions.isNotEmpty) {
                if (key == LogicalKeyboardKey.arrowDown ||
                    key == LogicalKeyboardKey.arrowUp) {
                  final direction =
                      key == LogicalKeyboardKey.arrowDown ? 1 : -1;
                  setState(() => _mentionActiveIndex = (_mentionActiveIndex +
                          direction +
                          _mentionSuggestions.length) %
                      _mentionSuggestions.length);
                  return KeyEventResult.handled;
                }
                if (key == LogicalKeyboardKey.escape) {
                  setState(() => _mentionSuggestions = []);
                  return KeyEventResult.handled;
                }
                if (key == LogicalKeyboardKey.enter) {
                  _selectMention(_mentionSuggestions[_mentionActiveIndex]);
                  return KeyEventResult.handled;
                }
              }
              if (key == LogicalKeyboardKey.enter &&
                  !HardwareKeyboard.instance.isShiftPressed) {
                if (!sending) send();
                return KeyEventResult.handled;
              }

              // When the composer is empty, use the arrow keys to browse
              // the conversation instead of moving an invisible caret.
              if (input.text.isEmpty &&
                  _messagesScrollController.hasClients &&
                  (key == LogicalKeyboardKey.arrowUp ||
                      key == LogicalKeyboardKey.arrowDown)) {
                final position = _messagesScrollController.position;
                final distance = position.viewportDimension * 0.7;
                final target = (position.pixels +
                        (key == LogicalKeyboardKey.arrowUp
                            ? -distance
                            : distance))
                    .clamp(
                      position.minScrollExtent,
                      position.maxScrollExtent,
                    )
                    .toDouble();
                _messagesScrollController.animateTo(
                  target,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                );
                return KeyEventResult.handled;
              }

              return KeyEventResult.ignored;
            },
            child: TextField(
              controller: input,
              minLines: 1,
              maxLines: 5,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) {
                if (_mentionSuggestions.isNotEmpty) {
                  _selectMention(_mentionSuggestions[_mentionActiveIndex]);
                } else if (!sending) {
                  send();
                }
              },
              onChanged: _composerChanged,
              decoration: const InputDecoration(
                hintText: 'Write a message…',
                border: InputBorder.none,
              ),
            ),
          )),
          IconButton(
              onPressed: sending ? null : send,
              icon: sending
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.send)),
        ])),
      ]),
    );
  }
}

// Screen for viewing and editing the signed-in user's profile and preferences.
