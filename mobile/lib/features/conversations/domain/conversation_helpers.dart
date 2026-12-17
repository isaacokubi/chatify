// Pure conversation-domain helpers shared by chat state and presentation.

List<dynamic> mergeMessages(List<dynamic> current, List<dynamic> fetched) {
  final merged = <dynamic>[];
  final indices = <String, int>{};
  for (final message in [...current, ...fetched]) {
    if (message is! Map || message['_id'] == null) {
      merged.add(message);
      continue;
    }
    final id = message['_id'].toString();
    final index = indices[id];
    if (index == null) {
      indices[id] = merged.length;
      merged.add(message);
    } else {
      merged[index] = message;
    }
  }
  merged.sort((a, b) {
    if (a is! Map || b is! Map) return 0;
    final aDate = DateTime.tryParse(a['createdAt']?.toString() ?? '');
    final bDate = DateTime.tryParse(b['createdAt']?.toString() ?? '');
    if (aDate == null || bDate == null) return 0;
    return aDate.compareTo(bDate);
  });
  return merged;
}

// Resolve a reply reference only against messages loaded for the active conversation.
// Supporting both a raw ID and a populated reference keeps old and new API payloads readable.
Map<String, dynamic>? findReplyTarget(
    List<dynamic> conversationMessages, dynamic replyTo) {
  final replyId = replyTo is Map
      ? (replyTo['_id'] ?? replyTo['id'])?.toString()
      : replyTo?.toString();
  if (replyId == null || replyId.isEmpty) return null;
  for (final item in conversationMessages) {
    if (item is Map && item['_id']?.toString() == replyId) {
      return Map<String, dynamic>.from(item);
    }
  }
  return null;
}

String? conversationPeerName(
    Map<String, dynamic> conversation, Map<String, dynamic>? currentUser) {
  if (conversation['type'] == 'group') return null;

  final currentIds = <String>{
    currentUser?['id']?.toString() ?? '',
    currentUser?['_id']?.toString() ?? '',
  }..remove('');
  final currentEmail =
      currentUser?['email']?.toString().trim().toLowerCase() ?? '';
  final rawParticipants = conversation['participants'];
  if (rawParticipants is! List) return null;

  String? firstAvailableName;
  for (final raw in rawParticipants) {
    if (raw is! Map) continue;
    final participant = Map<String, dynamic>.from(raw);
    final nested = participant['user'] is Map
        ? Map<String, dynamic>.from(participant['user'] as Map)
        : <String, dynamic>{};
    final id = (participant['_id'] ??
                participant['id'] ??
                participant['userId'] ??
                nested['_id'] ??
                nested['id'])
            ?.toString() ??
        '';
    final email = (participant['email'] ?? nested['email'])
            ?.toString()
            .trim()
            .toLowerCase() ??
        '';
    final name = (participant['name'] ??
                nested['name'] ??
                participant['displayName'] ??
                nested['displayName'] ??
                participant['username'] ??
                nested['username'])
            ?.toString()
            .trim() ??
        '';

    // Exclude the signed-in user by ID or email before choosing the chat peer.
    if ((id.isNotEmpty && currentIds.contains(id)) ||
        (currentEmail.isNotEmpty &&
            email.isNotEmpty &&
            email == currentEmail)) {
      continue;
    }
    if (name.isNotEmpty) return name;
    // Keep the first usable fallback name; null needs no explicit assignment.
  }
  return firstAvailableName;
}

// Extract candidate memories locally on the device. This is intentionally heuristic and
// suggestion-only: decrypted end-to-end encrypted messages never leave the device for analysis.
