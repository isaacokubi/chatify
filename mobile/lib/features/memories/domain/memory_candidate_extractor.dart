// Local-only, suggestion-only memory extraction. Decrypted message text never leaves the device.

List<Map<String, dynamic>> extractMemoryCandidatesLocally(String input) {
  final text = input.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.length < 8) return [];
  final candidates = <Map<String, dynamic>>[];
  final date = memoryDateFromText(text);
  final timeMatch = RegExp(
    r'\b(?:at\s+)?(1[0-2]|0?[1-9])(?::([0-5]\d))?\s?(AM|PM)\b',
    caseSensitive: false,
  ).firstMatch(text);
  final time = timeMatch
      ?.group(0)
      ?.replaceFirst(
        RegExp(r'^at\s+', caseSensitive: false),
        '',
      )
      .trim();
  if (RegExp(
    r'\b(meet(?:ing)?|appointment|doctor|interview|flight|deadline|due date|reservation|call with|scheduled|tomorrow|tonight|today|next week|this (?:morning|afternoon|evening)|on (?:monday|tuesday|wednesday|thursday|friday|saturday|sunday))\b',
    caseSensitive: false,
  ).hasMatch(text)) {
    candidates.add({
      'type': 'EVENT',
      'title': RegExp(r'\b(deadline|due date)\b', caseSensitive: false)
              .hasMatch(text)
          ? 'Deadline'
          : RegExp(r'\b(doctor|appointment)\b', caseSensitive: false)
                  .hasMatch(text)
              ? 'Appointment'
              : 'Upcoming event',
      'description': text,
      if (date != null) 'date': date.toIso8601String(),
      if (time != null) 'time': time,
    });
  }
  final task = RegExp(
    r'\b(?:remember to|don.t forget to|do not forget to|remind me to|need to|have to|must|todo|to-do|task is to)\s+(.+?)(?:[.!?]|$)',
    caseSensitive: false,
  ).firstMatch(text);
  if (task != null && (task.group(1)?.trim().length ?? 0) >= 4) {
    candidates.add({
      'type': 'TASK',
      'title': 'Reminder',
      'description': task.group(1)!.trim(),
      if (date != null) 'date': date.toIso8601String(),
      if (time != null) 'time': time,
    });
  }
  final hasMoney = RegExp(
    r'\b(?:KES|KSh|shillings?)\s*[0-9][0-9,]*(?:\.\d{1,2})?\b|\b(?:pay|paid|owe|owed|costs?|rent|bill|payment)\b[^.!?]{0,70}\b[0-9][0-9,]*(?:\.\d{1,2})?\b',
    caseSensitive: false,
  ).hasMatch(text);
  if (hasMoney) {
    candidates.add({
      'type': 'PAYMENT',
      'title': 'Payment or amount',
      'description': text,
    });
  }
  if (RegExp(
    r'\b(?:my birthday is|my anniversary is|i live in|i work at|i work in|i am based in|i.m based in|my job is|i work as|my goal is|my favorite|my favourite|i prefer|my child.s name is|my dog.s name is|my cat.s name is)\b',
    caseSensitive: false,
  ).hasMatch(text)) {
    candidates.add({
      'type': 'NOTE',
      'title':
          RegExp(r'birthday|anniversary', caseSensitive: false).hasMatch(text)
              ? 'Important date'
              : RegExp(r'prefer|favorite|favourite', caseSensitive: false)
                      .hasMatch(text)
                  ? 'Preference'
                  : RegExp(r'work|job', caseSensitive: false).hasMatch(text)
                      ? 'Work detail'
                      : 'Personal detail',
      'description': text,
    });
  }
  final seen = <String>{};
  return candidates
      .where((item) {
        final key = '${item['type']}:${item['title']}';
        return seen.add(key);
      })
      .take(3)
      .toList();
}

/// Extracts only explicitly supported memory dates and validates calendar
/// components before constructing a DateTime (which otherwise normalizes).
DateTime? memoryDateFromText(String input, {DateTime? now}) {
  final relative = RegExp(r'\btomorrow\b', caseSensitive: false);
  if (relative.hasMatch(input)) {
    final reference = now ?? DateTime.now();
    return DateTime(reference.year, reference.month, reference.day + 1);
  }
  const months = <String, int>{
    'january': 1,
    'february': 2,
    'march': 3,
    'april': 4,
    'may': 5,
    'june': 6,
    'july': 7,
    'august': 8,
    'september': 9,
    'october': 10,
    'november': 11,
    'december': 12,
  };
  final match = RegExp(
    r'\b(\d{1,2})\s+(January|February|March|April|May|June|July|August|September|October|November|December)\s+(\d{4})\b',
    caseSensitive: false,
  ).firstMatch(input);
  if (match == null) return null;
  final day = int.parse(match.group(1)!);
  final month = months[match.group(2)!.toLowerCase()]!;
  final year = int.parse(match.group(3)!);
  final parsed = DateTime(year, month, day);
  if (parsed.year != year || parsed.month != month || parsed.day != day) {
    return null;
  }
  return parsed;
}
