import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiException implements Exception {
  final int statusCode;
  final String message;
  const ApiException(this.statusCode, this.message);
  @override
  String toString() => message;
}

// Central HTTP client: adds the API base URL and authentication token, sends requests, and parses responses.
class Api {
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  final http.Client client;
  final DateTime Function() _now;
  Api({http.Client? client, DateTime Function()? now})
      : client = client ?? http.Client(),
        _now = now ?? DateTime.now;
  static const Duration _cachedResponseLifetime = Duration(days: 7);
  String get base => const String.fromEnvironment('CHATIFY_API',
      defaultValue: 'https://chatify-api-c1eh.onrender.com');
  String? token;
  // Cached GET responses let a previously signed-in user read the last synced
  // conversations and account data while the API or internet is unavailable.
  // The cache scope is derived from the authenticated account, never shared
  // between different signed-in users on the same device.
  bool lastResponseFromCache = false;
  bool offlineDataMode = false;
  String get accountScope => _cacheScope();
  // Coalesce simultaneous identical GETs (for example multiple widgets loading
  // the same profile/conversation) into one network request.
  final Map<String, Future<Map<String, dynamic>>> _inFlightGets = {};
  // Secure storage exposes whole-value writes, so serialize read/modify/write
  // operations for each account and conversation to avoid losing concurrent
  // queued messages.
  final Map<String, Future<void>> _outboxOperations = {};

  Future<T> _withOutboxLock<T>(
      String key, Future<T> Function() operation) async {
    final previous = _outboxOperations[key] ?? Future<void>.value();
    final release = Completer<void>();
    final current = previous.then((_) => release.future);
    _outboxOperations[key] = current;
    await previous;
    try {
      return await operation();
    } finally {
      release.complete();
      if (identical(_outboxOperations[key], current)) {
        _outboxOperations.remove(key);
      }
    }
  }

  String _stableCacheHash(String value) {
    var hash = 2166136261;
    for (final unit in value.codeUnits) {
      hash = ((hash ^ unit) * 16777619) & 0xffffffff;
    }
    return hash.toRadixString(16);
  }

  String _cacheScope() {
    final currentToken = token;
    if (currentToken == null || currentToken.isEmpty) return 'anonymous';
    final parts = currentToken.split('.');
    if (parts.length == 3) {
      try {
        final payload = jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
        );
        if (payload is Map) {
          final accountId =
              (payload['sub'] ?? payload['userId'] ?? payload['id'])
                  ?.toString();
          if (accountId != null && accountId.isNotEmpty) {
            return _stableCacheHash(accountId);
          }
        }
      } catch (_) {
        // Non-JWT tokens still get an isolated, stable cache namespace.
      }
    }
    return _stableCacheHash(currentToken);
  }

  String _cacheKey(String path, {String? accountScope}) =>
      'chatify_offline_v1_${accountScope ?? _cacheScope()}_${Uri.encodeComponent(path)}';

  // Private API and conversation caches may contain personal messages and records.
  // Migrate old plaintext preference entries only when secure storage accepts the
  // value, then remove the legacy copy. If secure storage is unavailable, do not
  // expose cached private data through plaintext SharedPreferences/localStorage.
  Future<String?> _readPrivateCacheValue(String key) async {
    try {
      final secure = await _secureStorage.read(key: key);
      if (secure != null && secure.isNotEmpty) {
        try {
          await (await SharedPreferences.getInstance()).remove(key);
        } catch (_) {}
        return secure;
      }
    } catch (_) {
      // Try one-time migration of a legacy plaintext cache below.
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      final legacy = preferences.getString(key);
      if (legacy == null || legacy.isEmpty) return null;
      try {
        await _secureStorage.write(key: key, value: legacy);
        await preferences.remove(key);
        return legacy;
      } catch (_) {
        // Never return plaintext cached conversations when secure storage fails.
        await preferences.remove(key);
        return null;
      }
    } catch (_) {
      return null;
    }
  }

  Future<void> _writePrivateCacheValue(String key, String value) async {
    try {
      await _secureStorage.write(key: key, value: value);
    } catch (_) {
      // Offline cache is optional; a secure-storage failure must not write
      // private records into plaintext browser storage.
    }
    try {
      // Remove any old plaintext copy, even if the secure write failed.
      await (await SharedPreferences.getInstance()).remove(key);
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> readCachedResponse(String path,
      {String? accountScope}) async {
    if (token == null || token!.isEmpty) return null;
    try {
      final key = _cacheKey(path, accountScope: accountScope);
      final cached = await _readPrivateCacheValue(key);
      if (cached == null || cached.isEmpty) return null;
      final decoded = jsonDecode(cached);
      if (decoded is! Map ||
          decoded['_chatifyCacheExpiresAt'] is! String ||
          decoded['data'] is! Map) {
        // Older cache entries had no expiry metadata. Drop them once so they
        // cannot become an indefinitely stale fallback after an upgrade.
        await _secureStorage.delete(key: key);
        return null;
      }
      final expiresAt = DateTime.tryParse(
          decoded['_chatifyCacheExpiresAt']?.toString() ?? '');
      if (expiresAt == null || !_now().isBefore(expiresAt)) {
        await _secureStorage.delete(key: key);
        return null;
      }
      return Map<String, dynamic>.from(decoded['data'] as Map);
    } catch (_) {
      // A corrupt cache must never break the app.
    }
    return null;
  }

  Future<void> _writeCachedResponse(String path, Map<String, dynamic> response,
      {String? accountScope}) async {
    if (token == null || token!.isEmpty) return;
    try {
      final cachedAt = _now().toUtc();
      final encoded = jsonEncode({
        '_chatifyCacheCreatedAt': cachedAt.toIso8601String(),
        '_chatifyCacheExpiresAt':
            cachedAt.add(_cachedResponseLifetime).toIso8601String(),
        'data': response,
      });
      // Keep individual entries bounded so large histories do not exhaust
      // secure storage or make a small device unresponsive.
      if (encoded.length > 700000) return;
      await _writePrivateCacheValue(
          _cacheKey(path, accountScope: accountScope), encoded);
    } catch (_) {
      // Caching is best-effort and must never break a successful API request.
    }
  }

  Future<void> _invalidateCachedResponses({String? accountScope}) async {
    final prefix = 'chatify_offline_v1_${accountScope ?? _cacheScope()}_';
    try {
      final secureValues = await _secureStorage.readAll();
      for (final key
          in secureValues.keys.where((key) => key.startsWith(prefix))) {
        await _secureStorage.delete(key: key);
      }
    } catch (_) {
      // Invalidation is best-effort; the mutation result must remain visible.
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      for (final key
          in preferences.getKeys().where((key) => key.startsWith(prefix))) {
        await preferences.remove(key);
      }
    } catch (_) {}
  }

  String _conversationSnapshotKey(String conversationId) =>
      'chatify_secure_messages_v1_${_cacheScope()}_${_stableCacheHash(conversationId)}';

  String _conversationMetadataKey(String conversationId) =>
      'chatify_secure_conversation_v1_${_cacheScope()}_${_stableCacheHash(conversationId)}';

  String _outgoingMessageOutboxKey(String conversationId,
          {String? accountScope}) =>
      'chatify_secure_outbox_v1_${accountScope ?? _cacheScope()}_${_stableCacheHash(conversationId)}';

  // The outbox contains encrypted envelopes and retry metadata only. Never
  // fall back to plaintext preferences if secure storage is unavailable.
  Future<List<Map<String, dynamic>>> readOutgoingMessageOutbox(
      String conversationId,
      {String? accountScope}) async {
    if (token == null || token!.isEmpty) return [];
    final encoded = await _secureStorage.read(
        key: _outgoingMessageOutboxKey(conversationId,
            accountScope: accountScope));
    if (encoded == null || encoded.isEmpty) return [];
    final decoded = jsonDecode(encoded);
    if (decoded is! List) {
      throw StateError('The secure outgoing-message queue is invalid.');
    }
    return decoded
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .where(
            (item) => item['clientMutationId'] is String && item['body'] is Map)
        .toList();
  }

  Future<void> enqueueOutgoingMessage(
      String conversationId, Map<String, dynamic> item) async {
    if (token == null || token!.isEmpty) {
      throw StateError('Sign in before saving an outgoing message for retry.');
    }
    final mutationId = item['clientMutationId']?.toString() ?? '';
    if (mutationId.length < 16 || mutationId.length > 100) {
      throw ArgumentError(
          'A stable message ID is required for offline queuing.');
    }
    final accountScope = _cacheScope();
    final key =
        _outgoingMessageOutboxKey(conversationId, accountScope: accountScope);
    await _withOutboxLock(key, () async {
      final queued = await readOutgoingMessageOutbox(conversationId,
          accountScope: accountScope);
      if (queued.any((entry) => entry['clientMutationId'] == mutationId))
        return;
      if (queued.length >= 50) {
        throw StateError(
            'The secure outgoing queue is full. Connect and send queued messages before adding more.');
      }
      queued.add(item);
      final encoded = jsonEncode(queued);
      if (encoded.length > 700000) {
        throw StateError(
            'The secure outgoing queue is full. Connect and send queued messages before adding more.');
      }
      await _secureStorage.write(key: key, value: encoded);
    });
  }

  Future<void> removeOutgoingMessageFromOutbox(
      String conversationId, String mutationId,
      {String? accountScope}) async {
    final scope = accountScope ?? _cacheScope();
    final key = _outgoingMessageOutboxKey(conversationId, accountScope: scope);
    await _withOutboxLock(key, () async {
      final queued =
          await readOutgoingMessageOutbox(conversationId, accountScope: scope);
      queued.removeWhere((item) => item['clientMutationId'] == mutationId);
      if (queued.isEmpty) {
        await _secureStorage.delete(key: key);
      } else {
        await _secureStorage.write(key: key, value: jsonEncode(queued));
      }
    });
  }

  Future<Map<String, dynamic>?> readConversationMetadata(
      String conversationId) async {
    try {
      final encoded = await _readPrivateCacheValue(
          _conversationMetadataKey(conversationId));
      if (encoded == null || encoded.isEmpty) return null;
      final decoded = jsonDecode(encoded);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      // A corrupt cache must not block online use.
    }
    return null;
  }

  Future<void> writeConversationMetadata(
      String conversationId, Map<String, dynamic> conversation) async {
    try {
      final encoded = jsonEncode(conversation);
      if (encoded.length <= 200000) {
        await _writePrivateCacheValue(
            _conversationMetadataKey(conversationId), encoded);
      }
    } catch (_) {
      // Do not let local cache failures affect normal messaging.
    }
  }

  Future<List<dynamic>?> readConversationSnapshot(String conversationId) async {
    try {
      final encoded = await _readPrivateCacheValue(
          _conversationSnapshotKey(conversationId));
      if (encoded == null || encoded.isEmpty) return null;
      final decoded = jsonDecode(encoded);
      if (decoded is List) return List<dynamic>.from(decoded);
    } catch (_) {
      // A corrupt cache must not block online use.
    }
    return null;
  }

  Future<void> writeConversationSnapshot(
      String conversationId, List<dynamic> messages) async {
    try {
      // Avoid storing an unbounded history in one secure-storage value.
      final bounded = messages.length > 300
          ? messages.sublist(messages.length - 300)
          : messages;
      final value = jsonEncode(bounded);
      if (value.length > 900000) return;
      await _writePrivateCacheValue(
          _conversationSnapshotKey(conversationId), value);
    } catch (_) {
      // Local persistence is best-effort and must not interrupt chat delivery.
    }
  }

  Future<void> restore() async {
    try {
      token = await _secureStorage.read(key: 'token');
    } catch (_) {
      token = null;
    }
    final preferences = await SharedPreferences.getInstance();
    // Restore browser sessions from persistent fallback storage if secure
    // storage is unavailable; native still migrates its legacy token once.
    if (token == null) {
      final legacyToken = preferences.getString('token');
      if (legacyToken != null && legacyToken.isNotEmpty) {
        token = legacyToken;
        try {
          await _secureStorage.write(key: 'token', value: legacyToken);
          if (!kIsWeb) await preferences.remove('token');
        } catch (_) {
          // Keep fallback token so the account can restore while offline.
        }
      }
    }
  }

  Future<void> saveToken(String value) async {
    token = value;
    var secureWriteSucceeded = false;
    try {
      await _secureStorage.write(key: 'token', value: value);
      secureWriteSucceeded = true;
    } catch (_) {}
    if (kIsWeb || !secureWriteSucceeded) {
      await (await SharedPreferences.getInstance()).setString('token', value);
    }
  }

  Future<void> clearToken() async {
    token = null;
    try {
      await _secureStorage.delete(key: 'token');
    } catch (_) {}
    await (await SharedPreferences.getInstance()).remove('token');
  }

  Future<Map<String, dynamic>> call(String method, String path,
      [Map<String, dynamic>? body]) {
    final accountScope = _cacheScope();
    if (method != 'GET') {
      return _callUncoalesced(method, path, body, accountScope: accountScope);
    }
    final key = '$accountScope|$path';
    final existing = _inFlightGets[key];
    if (existing != null) return existing;
    final request =
        _callUncoalesced(method, path, body, accountScope: accountScope);
    _inFlightGets[key] = request;
    return request.whenComplete(() {
      if (identical(_inFlightGets[key], request)) _inFlightGets.remove(key);
    });
  }

  /// GET a resource, returning null only when the request fails and no secure
  /// account-scoped cached response is available.
  Future<Map<String, dynamic>?> cachedGet(String path) =>
      readCachedResponse(path);

  Future<Map<String, dynamic>> _callUncoalesced(
      String method, String path, Map<String, dynamic>? body,
      {String? accountScope}) async {
    final scope = accountScope ?? _cacheScope();
    final requestToken = token;
    final h = {
      'Content-Type': 'application/json',
      if (requestToken != null) 'Authorization': 'Bearer $requestToken'
    };
    final u = Uri.parse('$base$path');
    // Check whether a previous response is available before waiting on the
    // network. A cached signed-in user should not wait through long API cold-start
    // timeouts just to open their saved chats while offline.
    final cachedBeforeRequest = method == 'GET'
        ? await readCachedResponse(path, accountScope: scope)
        : null;
    // Daraja may need one OAuth request followed by the STK request. Give
    // payment initiation enough time to finish so the UI doesn't report a
    // timeout while Safaricom may already be processing the prompt.
    final requestTimeout = cachedBeforeRequest != null
        ? const Duration(seconds: 5)
        : ((path.contains('/api/payments/') && path.endsWith('/initiate')) ||
                path.endsWith('/stk-push') ||
                (path.contains('/pos/charges/') && path.endsWith('/stk')))
            ? const Duration(seconds: 35)
            : const Duration(seconds: 20);
    Future<http.Response> sendRequest() {
      if (method == 'POST') {
        return client.post(u, headers: h, body: jsonEncode(body ?? {}));
      } else if (method == 'PATCH') {
        return client.patch(u, headers: h, body: jsonEncode(body ?? {}));
      } else if (method == 'PUT') {
        return client.put(u, headers: h, body: jsonEncode(body ?? {}));
      } else if (method == 'DELETE') {
        return client.delete(u,
            headers: h, body: body == null ? null : jsonEncode(body));
      }
      return client.get(u, headers: h);
    }

    late http.Response r;
    lastResponseFromCache = false;
    try {
      r = await sendRequest().timeout(requestTimeout);
    } on TimeoutException {
      // Retry only safe GET requests. Writes and payments are never replayed.
      if (method != 'GET') rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 500));
      try {
        r = await sendRequest().timeout(cachedBeforeRequest != null
            ? const Duration(seconds: 5)
            : const Duration(seconds: 25));
      } catch (retryError) {
        if (method == 'GET') offlineDataMode = true;
        final cached = await readCachedResponse(path, accountScope: scope);
        if (cached != null) {
          lastResponseFromCache = true;
          offlineDataMode = true;
          return cached;
        }
        if (retryError is TimeoutException) {
          throw ApiException(408,
              'Chatify is taking longer than expected to respond. Check your connection and retry.');
        }
        rethrow;
      }
    } catch (_) {
      // A failed read should fall back to the last account-scoped response.
      // Never do this for POST/PATCH/PUT/DELETE, especially payment requests.
      if (method == 'GET') {
        offlineDataMode = true;
        final cached = await readCachedResponse(path, accountScope: scope);
        if (cached != null) {
          lastResponseFromCache = true;
          offlineDataMode = true;
          return cached;
        }
      }
      rethrow;
    }

    // A server outage can also arrive as HTTP 5xx rather than a socket error.
    // Use cached data for reads only; authentication failures still surface.
    if (method == 'GET' && r.statusCode >= 500) {
      offlineDataMode = true;
      final cached = await readCachedResponse(path, accountScope: scope);
      if (cached != null) {
        lastResponseFromCache = true;
        offlineDataMode = true;
        return cached;
      }
    }
    // API routes must return JSON. Render/Vercel error pages and stale deployments
    // sometimes return HTML (starting with "<"), which jsonDecode would expose as
    // an unhelpful FormatException when the Business tab loads.
    dynamic decoded;
    if (r.body.trim().isNotEmpty) {
      try {
        decoded = jsonDecode(r.body);
      } on FormatException {
        final contentType = r.headers['content-type'] ?? '';
        final bodyStart = r.body.trimLeft();
        final looksLikeHtml = contentType.contains('text/html') ||
            bodyStart.startsWith('<!DOCTYPE') ||
            bodyStart.startsWith('<html') ||
            bodyStart.startsWith('<');
        if (looksLikeHtml) {
          throw ApiException(
            r.statusCode,
            'The service returned an unexpected response. Please try again shortly.',
          );
        }
        throw ApiException(r.statusCode,
            'The service returned an unexpected response. Please try again shortly.');
      }
    } else {
      decoded = <String, dynamic>{};
    }
    if (r.statusCode >= 400) {
      throw ApiException(
          r.statusCode,
          decoded is Map && decoded['error'] != null
              ? decoded['error'].toString()
              : 'Your request could not be completed. Please try again.');
    }
    final result = decoded is Map
        ? Map<String, dynamic>.from(decoded)
        : <String, dynamic>{'data': decoded};
    if (method == 'GET') {
      offlineDataMode = false;
      await _writeCachedResponse(path, result, accountScope: scope);
    } else {
      await _invalidateCachedResponses(accountScope: scope);
    }
    return result;
  }

  Future<Map<String, dynamic>> paymentStatus(String paymentId) =>
      call('GET', '/api/payments/$paymentId');

  Future<Map<String, dynamic>> publicStatus() async {
    final response = await client
        .get(Uri.parse('$base/api/status'))
        .timeout(const Duration(seconds: 10));
    final decoded = jsonDecode(response.body);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    throw const FormatException('Service status response was not an object.');
  }
}

String? normalizeKenyanPhone(String value) {
  final digits = value.trim().replaceAll(RegExp(r'[\s()+-]'), '');
  if (RegExp(r'^0[17]\d{8}$').hasMatch(digits)) {
    return '254${digits.substring(1)}';
  }
  if (RegExp(r'^\+?254[17]\d{8}$').hasMatch(digits)) {
    return digits.replaceFirst('+', '');
  }
  return null;
}
