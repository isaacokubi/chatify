part of '../../../main.dart';

// Workspace destinations are included only after the authenticated account's
// memberships have been resolved. Standard chat accounts do not see empty modules.
List<String> homeDestinationKeysForRole(
  String? role, {
  bool includeBusiness = false,
  bool includeSchool = false,
}) {
  if (role?.trim().toLowerCase() == 'admin') {
    return const ['chats', 'contacts', 'profile', 'admin'];
  }
  return [
    'chats',
    if (includeBusiness) 'business',
    'contacts',
    'profile',
    if (includeSchool) 'school',
  ];
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

// Coordinates the Home tabs and selections, and loads the data displayed in each section.
class _HomeState extends State<Home> {
  AppState? _observedAppState;
  int tab = 0;
  bool showMemoriesInChats = false;
  bool _workspaceAccessLoaded = false;
  bool _hasBusinessAccess = false, _ownsBusiness = false;
  bool _hasSchoolAccess = false, _ownsSchool = false;
  static const int _homePageSize = 20;
  int chatPage = 1,
      chatTotal = 0,
      memoryPage = 1,
      memoryTotal = 0,
      contactsPage = 1,
      contactsTotal = 0;
  final Map<int, String> chatCursors = {}, memoryCursors = {};
  List<dynamic> chats = [], users = [], memories = [];
  final Set<String> _deletingMemoryIds = {};
  final Set<String> _deletingContactIds = {};
  // Sparks are short-lived status updates that expire after 24 hours.
  List<dynamic> sparks = [];
  bool sparksLoading = false;
  bool loading = false;
  bool offlineDataMode = false;
  bool selectingChats = false;
  final Set<String> selectedConversationIds = {};
  bool memoriesLoading = false, usersLoading = false;
  String contactQuery = '';
  String phoneQuery = '';
  List<dynamic> savedContacts = [], phoneResults = [];
  bool contactsLoading = false, phoneSearching = false;
  Timer? _phoneSearchDebounce;
  String? chatsError, memoriesError, usersError;
  AppState get app => context.read<AppState>();
  int _lastMessageEventVersion = 0;

  void _onAppStateChanged() {
    final version = app.messageEventVersion;
    if (version == _lastMessageEventVersion) return;
    _lastMessageEventVersion = version;
    if (tab == 0) unawaited(loadChats());
  }

  @override
  void initState() {
    super.initState();
    _observedAppState = app;
    _lastMessageEventVersion = app.messageEventVersion;
    app.addListener(_onAppStateChanged);
    loadChats();
    loadSavedContacts();
    loadSparks();
    unawaited(_loadWorkspaceAccess());
  }

  Future<void> _loadWorkspaceAccess() async {
    final role = app.user?['role']?.toString().trim().toLowerCase();
    if (role == 'admin') {
      if (mounted) setState(() => _workspaceAccessLoaded = true);
      return;
    }
    final userId = (app.user?['id'] ?? app.user?['_id'] ?? '').toString();
    try {
      final results = await Future.wait<Map<String, dynamic>>([
        app.api.call('GET', '/api/business/organizations')
            .catchError((_) => <String, dynamic>{}),
        app.api.call('GET', '/api/schools')
            .catchError((_) => <String, dynamic>{}),
      ]);
      final organizations = (results[0]['organizations'] as List? ?? const [])
          .whereType<Map>()
          .toList();
      final schools = (results[1]['schools'] as List? ?? const [])
          .whereType<Map>()
          .toList();
      String idOf(dynamic value) => value is Map
          ? (value['_id'] ?? value['id'] ?? '').toString()
          : (value ?? '').toString();
      if (!mounted) return;
      setState(() {
        _hasBusinessAccess = organizations.isNotEmpty;
        _ownsBusiness = organizations.any(
          (organization) => idOf(organization['ownerId']) == userId,
        );
        _hasSchoolAccess = schools.isNotEmpty;
        _ownsSchool = schools.any((school) => school['isOwner'] == true);
        _workspaceAccessLoaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _workspaceAccessLoaded = true);
    }
  }

  void _toggleConversationSelection(String id) {
    setState(() {
      if (!selectedConversationIds.add(id)) selectedConversationIds.remove(id);
      if (selectedConversationIds.isEmpty) selectingChats = false;
    });
  }

  Future<void> _deleteSelectedConversations() async {
    final ids = selectedConversationIds.toList();
    if (ids.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
            'Delete ${ids.length} conversation${ids.length == 1 ? '' : 's'}?'),
        content: Text(
            'This removes the selected conversation${ids.length == 1 ? '' : 's'} from your chat list only. Other participants keep their copies. A new message can make a conversation appear again.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Delete for me')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final deletedIds = <String>{};
    try {
      // The API caps each batch at 100 IDs. Chunk large selections so
      // Select all still works for accounts with hundreds of conversations.
      for (var offset = 0; offset < ids.length; offset += 100) {
        final batch = ids.skip(offset).take(100).toList();
        await app.api.call(
            'POST', '/api/conversations/delete', {'conversationIds': batch});
        deletedIds.addAll(batch);
      }
      if (mounted) {
        setState(() {
          chats.removeWhere(
              (c) => c is Map && deletedIds.contains(c['_id']?.toString()));
          selectedConversationIds.clear();
          selectingChats = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                '${deletedIds.length} conversation${deletedIds.length == 1 ? '' : 's'} deleted from your chat list.')));
      }
    } catch (error) {
      // Preserve the successful part of a large batch operation and leave only
      // the remaining conversations selected so the user can retry safely.
      if (mounted) {
        setState(() {
          chats.removeWhere(
              (c) => c is Map && deletedIds.contains(c['_id']?.toString()));
          selectedConversationIds.removeAll(deletedIds);
          if (selectedConversationIds.isEmpty) selectingChats = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(deletedIds.isEmpty
                ? friendlyErrorMessage(error)
                : 'Deleted ' +
                    deletedIds.length.toString() +
                    ' conversations. Some remaining items could not be deleted: ' +
                    friendlyErrorMessage(error))));
      }
    }
  }

  // Load the signed-in user's active Sparks and those shared by saved contacts.
  Future<void> loadSparks() async {
    if (!mounted) return;
    setState(() => sparksLoading = true);
    try {
      final result = await app.api.call('GET', '/api/sparks');
      if (!mounted) return;
      setState(() {
        sparks = List<dynamic>.from(result['sparks'] ?? const []);
        sparksLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => sparksLoading = false);
    }
  }

  // Create a 24-hour Spark as text, an image, or a short video.
  Future<void> _createSpark() async {
    final kind = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
          child: Wrap(children: [
        ListTile(
            leading: const Icon(Icons.text_fields),
            title: const Text('Text Spark'),
            onTap: () => Navigator.pop(sheetContext, 'text')),
        ListTile(
            leading: const Icon(Icons.image_outlined),
            title: const Text('Photo Spark'),
            onTap: () => Navigator.pop(sheetContext, 'image')),
        ListTile(
            leading: const Icon(Icons.videocam_outlined),
            title: const Text('Video Spark'),
            subtitle: const Text('Up to 8 MB'),
            onTap: () => Navigator.pop(sheetContext, 'video')),
      ])),
    );
    if (kind == null || !mounted) return;
    try {
      final Map<String, dynamic> payload = {'text': ''};
      if (kind == 'text') {
        final text = await showDialog<String>(
            context: context, builder: (_) => const _CreateSparkTextDialog());
        if (text == null || text.trim().isEmpty || !mounted) return;
        payload['text'] = text.trim();
      } else if (kind == 'image') {
        final file = await ImagePicker()
            .pickImage(source: ImageSource.gallery, imageQuality: 85);
        if (file == null) return;
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty || bytes.length > 8 * 1024 * 1024)
          throw const FormatException('Choose an image no larger than 8 MB.');
        final lower = file.name.toLowerCase();
        final mime = lower.endsWith('.png')
            ? 'image/png'
            : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
        payload.addAll({
          'mediaData': base64Encode(bytes),
          'mimeType': mime,
          'mediaType': 'image'
        });
      } else {
        final selected = await FilePicker.platform.pickFiles(
            type: FileType.video, withData: true, allowMultiple: false);
        if (selected == null || selected.files.isEmpty) return;
        final file = selected.files.first;
        final bytes = file.bytes;
        if (bytes == null || bytes.isEmpty || bytes.length > 8 * 1024 * 1024)
          throw const FormatException('Choose a video no larger than 8 MB.');
        final ext = (file.extension ?? '').toLowerCase();
        final mime = switch (ext) {
          'mp4' => 'video/mp4',
          'mov' => 'video/quicktime',
          'webm' => 'video/webm',
          _ => throw const FormatException(
              'Supported video formats: MP4, MOV and WebM.'),
        };
        payload.addAll({
          'mediaData': base64Encode(bytes),
          'mimeType': mime,
          'mediaType': 'video'
        });
      }
      await app.api.call('POST', '/api/sparks', payload);
      await loadSparks();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Your Spark is live for 24 hours.')));
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text('Could not share Spark: ${friendlyErrorMessage(error)}')));
    }
  }

  void _viewSpark(Map<String, dynamic> spark) {
    final isMine = spark['isMine'] == true;
    final authorId = spark['authorId']?.toString();
    final selectedId = spark['_id']?.toString();
    final expiresAt = DateTime.tryParse(spark['expiresAt']?.toString() ?? '');
    if (expiresAt != null && !expiresAt.isAfter(DateTime.now())) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This Spark has expired.')),
        );
      }
      unawaited(loadSparks());
      return;
    }
    final sequence = sparks
        .whereType<Map>()
        .map((raw) => Map<String, dynamic>.from(raw))
        .where((item) {
      final expiry = DateTime.tryParse(item['expiresAt']?.toString() ?? '');
      if (expiry != null && !expiry.isAfter(DateTime.now())) return false;
      if (isMine) return item['isMine'] == true;
      return item['isMine'] != true &&
          (authorId == null || authorId.isEmpty
              ? item['_id']?.toString() == spark['_id']?.toString()
              : item['authorId']?.toString() == authorId);
    }).toList()
      ..sort((a, b) => _sparkCreatedAt(a).compareTo(_sparkCreatedAt(b)));
    if (!sequence.any((item) => item['_id']?.toString() == selectedId)) {
      sequence.add(spark);
      sequence.sort((a, b) => _sparkCreatedAt(a).compareTo(_sparkCreatedAt(b)));
    }
    final initialIndex = sequence.indexWhere(
      (item) => item['_id']?.toString() == selectedId,
    );
    if (sequence.isEmpty || initialIndex < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This Spark is unavailable.')),
      );
      unawaited(loadSparks());
      return;
    }
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (dialogContext, _, __) => _SparkStatusViewer(
        items: sequence,
        initialIndex: initialIndex,
        onViewed: (item) {
          final id = item['_id']?.toString();
          if (item['isMine'] == true ||
              item['hasViewed'] == true ||
              id == null ||
              id.isEmpty) return;
          unawaited(app.api
              .call('POST', '/api/sparks/$id/view', {})
              .then((_) => loadSparks())
              .catchError((_) {}));
        },
        onDelete: (item) async {
          try {
            await app.api.call('DELETE', '/api/sparks/${item['_id']}');
            await loadSparks();
            if (dialogContext.mounted) Navigator.pop(dialogContext);
          } catch (error) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                    content: Text(
                        'Could not delete Spark: ${friendlyErrorMessage(error)}')),
              );
            }
          }
        },
      ),
    );
  }

  DateTime _sparkCreatedAt(Map<String, dynamic> spark) =>
      DateTime.tryParse(spark['createdAt']?.toString() ?? '') ??
      DateTime.fromMillisecondsSinceEpoch(0);

  Widget _sparksStrip() {
    final theme = Theme.of(context);
    final mySparks =
        sparks.where((item) => item is Map && item['isMine'] == true).toList();
    final ownSpark = mySparks.isEmpty
        ? null
        : Map<String, dynamic>.from(mySparks.first as Map);
    final otherSparks =
        sparks.where((item) => item is Map && item['isMine'] != true).toList();
    return SizedBox(
      height: 112,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        children: [
          SizedBox(
            width: 76,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap:
                  ownSpark == null ? _createSpark : () => _viewSpark(ownSpark),
              child: Column(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: ownSpark == null
                              ? null
                              : LinearGradient(colors: [
                                  theme.colorScheme.primary,
                                  theme.colorScheme.tertiary,
                                ]),
                        ),
                        child: ClipOval(
                          child: SizedBox(
                            width: 50,
                            height: 50,
                            child: ColoredBox(
                              color: theme.colorScheme.primaryContainer,
                              child: ownSpark == null
                                  ? const Icon(Icons.auto_awesome_outlined,
                                      size: 28)
                                  : _sparkPreview(
                                      ownSpark,
                                      onTap: () => _viewSpark(ownSpark),
                                    ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: GestureDetector(
                          onTap: _createSpark,
                          child: CircleAvatar(
                            radius: 11,
                            backgroundColor: theme.colorScheme.primary,
                            child: const Icon(Icons.add,
                                size: 16, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text('Your Spark',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ),
          for (final item in otherSparks)
            Builder(builder: (context) {
              final spark = Map<String, dynamic>.from(item as Map);
              final name = spark['authorName']?.toString() ?? 'Chatify user';
              final mediaType = spark['mediaType']?.toString();
              final preview = _sparkPreview(
                spark,
                onTap: () => _viewSpark(spark),
              );
              return SizedBox(
                width: 76,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _viewSpark(spark),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(colors: [
                            theme.colorScheme.primary,
                            theme.colorScheme.tertiary,
                          ]),
                        ),
                        child: ClipOval(
                          child: SizedBox(
                            width: 50,
                            height: 50,
                            child: ColoredBox(
                              color: theme.colorScheme.surface,
                              child: Stack(fit: StackFit.expand, children: [
                                preview,
                                if (mediaType == 'video')
                                  const Center(
                                      child: Icon(Icons.play_circle_fill,
                                          color: Colors.white, size: 25)),
                              ]),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              );
            }),
          if (sparksLoading)
            const SizedBox(
                width: 60,
                child: Center(
                    child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2)))),
        ],
      ),
    );
  }

  Widget _sparkPreview(Map<String, dynamic> spark, {VoidCallback? onTap}) {
    final mediaUrl = spark['mediaUrl']?.toString() ?? '';
    final mediaType = spark['mediaType']?.toString();
    final text = spark['text']?.toString().trim() ?? '';
    if (mediaType == 'image' && mediaUrl.startsWith('https://')) {
      return Image.network(
        mediaUrl,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined),
      );
    }
    if (mediaType == 'image' && mediaUrl.startsWith('data:image/')) {
      return Image.memory(
        base64Decode(mediaUrl.split(',').last),
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined),
      );
    }
    if (mediaType == 'video' && mediaUrl.startsWith('https://')) {
      return _SparkVideoThumbnail(url: mediaUrl, onTap: onTap);
    }
    if (mediaType == 'video') return const Icon(Icons.play_circle_outline);
    if (text.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.all(5),
        child: Center(
          child: Text(
            text,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ),
      );
    }
    return const Icon(Icons.auto_awesome_outlined);
  }

  // Opens a chat avatar in a full-screen image viewer when the user taps it.
  void _showExpandedAvatar({required String name, required String imageUrl}) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(18),
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            Center(
              child: imageUrl.startsWith('https://')
                  ? InteractiveViewer(
                      minScale: 0.8,
                      maxScale: 4,
                      child: Image.network(
                        imageUrl,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) =>
                            _largeAvatarFallback(name),
                      ),
                    )
                  : _largeAvatarFallback(name),
            ),
            IconButton(
              tooltip: 'Close profile picture',
              onPressed: () => Navigator.pop(dialogContext),
              icon: const Icon(Icons.close, color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }

  Widget _largeAvatarFallback(String name) {
    final label = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return CircleAvatar(
      radius: 100,
      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      child: Text(label,
          style: const TextStyle(fontSize: 64, fontWeight: FontWeight.w700)),
    );
  }

  Future<void> loadChats() async {
    // Keep the current list visible while refreshing so a slow/waking API does
    // not replace usable content with a full-screen spinner.
    if (chats.isEmpty) setState(() => loading = true);
    try {
      if (chatPage == 1) chatCursors.clear();
      final cursor = chatCursors[chatPage];
      final path = cursor == null
          ? '/api/conversations?page=$chatPage&limit=$_homePageSize'
          : '/api/conversations?limit=$_homePageSize&cursor=${Uri.encodeQueryComponent(cursor)}';
      final result = await app.api.call('GET', path);
      final nextCursor = result['nextCursor'];
      if (nextCursor is String && nextCursor.isNotEmpty) {
        chatCursors[chatPage + 1] = nextCursor;
      } else {
        chatCursors.remove(chatPage + 1);
      }
      chats = List<dynamic>.from(result['conversations'] ?? []);
      chatTotal = (result['total'] as num?)?.toInt() ?? chats.length;
      chatsError = null;
      offlineDataMode = app.api.offlineDataMode;
    } catch (error) {
      chatsError = friendlyErrorMessage(error);
      offlineDataMode = app.api.offlineDataMode;
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> search(String q) async {
    contactQuery = q;
    if (q.trim().length < 2) {
      setState(() {
        users = [];
        usersError = null;
        usersLoading = false;
      });
      return;
    }
    setState(() {
      usersLoading = true;
      usersError = null;
    });
    try {
      final found = List<dynamic>.from((await app.api.call('GET',
                  '/api/users/search?q=${Uri.encodeQueryComponent(q.trim())}'))[
              'users'] ??
          []);
      if (mounted && contactQuery == q) setState(() => users = found);
    } catch (error) {
      if (mounted && contactQuery == q) {
        setState(() => usersError = friendlyErrorMessage(error));
      }
    } finally {
      if (mounted && contactQuery == q) setState(() => usersLoading = false);
    }
  }

  Future<void> loadMemories() async {
    if (memories.isEmpty) setState(() => memoriesLoading = true);
    try {
      if (memoryPage == 1) memoryCursors.clear();
      final cursor = memoryCursors[memoryPage];
      final path = cursor == null
          ? '/api/memories?page=$memoryPage&limit=$_homePageSize'
          : '/api/memories?limit=$_homePageSize&cursor=${Uri.encodeQueryComponent(cursor)}';
      final result = await app.api.call('GET', path);
      final nextCursor = result['nextCursor'];
      if (nextCursor is String && nextCursor.isNotEmpty) {
        memoryCursors[memoryPage + 1] = nextCursor;
      } else {
        memoryCursors.remove(memoryPage + 1);
      }
      memories = List<dynamic>.from(result['memories'] ?? []);
      memoryTotal = (result['total'] as num?)?.toInt() ?? memories.length;
      memoriesError = null;
      offlineDataMode = app.api.offlineDataMode;
      if (mounted) setState(() {});
    } catch (error) {
      memoriesError = friendlyErrorMessage(error);
      if (mounted) setState(() {});
    } finally {
      if (mounted) setState(() => memoriesLoading = false);
    }
  }

  Future<void> _openMemoryConversation(Map<String, dynamic> memory) async {
    final conversationId = memory['conversationId']?.toString();
    if (conversationId == null || conversationId.isEmpty) return;
    try {
      final result = await app.api.call(
          'GET', '/api/conversations/${Uri.encodeComponent(conversationId)}');
      if (!mounted) return;
      await Navigator.push<void>(
          context,
          MaterialPageRoute<void>(
            builder: (_) => Chat(
              conversation: Map<String, dynamic>.from(result['conversation']),
            ),
          ));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Could not open the conversation: ${friendlyErrorMessage(error)}')));
      }
    }
  }

  Future<void> _deleteMemoryCard(Map<String, dynamic> memory) async {
    final id = memory['_id']?.toString() ?? '';
    if (id.isEmpty || _deletingMemoryIds.contains(id)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete saved memory?'),
        content: Text(
            'Delete “${memory['title'] ?? 'Memory'}” from your saved memories?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _deletingMemoryIds.contains(id))
      return;
    await _deleteMemory(id, alreadyRemoved: false);
  }

  Future<void> _deleteMemory(String id, {required bool alreadyRemoved}) async {
    if (id.isEmpty || _deletingMemoryIds.contains(id)) return;
    _deletingMemoryIds.add(id);
    try {
      await app.api.call('DELETE', '/api/memories/$id');
      if (!mounted) return;
      setState(() {
        memories.removeWhere(
            (item) => item is Map && item['_id']?.toString() == id);
      });
    } catch (error) {
      if (!mounted) return;
      if (alreadyRemoved) await loadMemories();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                'Could not delete memory: ${friendlyErrorMessage(error)}')),
      );
    } finally {
      _deletingMemoryIds.remove(id);
    }
  }

  Future<void> _toggleMemoryCompleted(Map<String, dynamic> memory) async {
    final completed = memory['completed'] != true;
    try {
      await app.api.call(
        'PATCH',
        '/api/memories/${memory['_id']}',
        {'completed': completed},
      );
      if (!mounted) return;
      setState(() {
        for (final item in memories.whereType<Map>()) {
          if (item['_id']?.toString() == memory['_id']?.toString()) {
            item['completed'] = completed;
          }
        }
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                'Could not update memory: ${friendlyErrorMessage(error)}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = context.watch<AppState>().user?['role']?.toString();
    final isAdmin = role?.trim().toLowerCase() == 'admin';
    final destinationKeys = homeDestinationKeysForRole(
      role,
      includeBusiness: !isAdmin && _workspaceAccessLoaded && _hasBusinessAccess,
      includeSchool: !isAdmin && _workspaceAccessLoaded && _hasSchoolAccess,
    );
    final selectedTab = tab.clamp(0, destinationKeys.length - 1).toInt();
    final activeDestination = destinationKeys[selectedTab];
    final titles = <String, String>{
      'chats': 'Chats',
      'business': 'Business',
      'contacts': 'Contacts',
      'profile': 'Profile',
      'school': 'School',
      'admin': 'Admin',
    };
    final pagesByKey = <String, Widget>{
      'chats': _chatHub(),
      if (!isAdmin && _hasBusinessAccess && _ownsBusiness)
        'business': BusinessOwnerDashboard(
          apiCall: (String method, String path,
                  [Map<String, dynamic>? body]) =>
              app.api.call(method, path, body),
          currentUserId:
              (app.user?['id'] ?? app.user?['_id'] ?? '').toString(),
          onManage: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const BusinessHub(),
          )),
          onOpenCatalog: (organizationId) =>
              Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => BusinessHub(
              initialTab: 0,
              initialOrganizationId: organizationId,
            ),
          )),
          onOpenCustomers: (organizationId) =>
              Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => BusinessHub(
              initialTab: 1,
              initialOrganizationId: organizationId,
            ),
          )),
          onOpenSales: (organizationId) =>
              Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => BusinessHub(
              initialTab: 2,
              initialOrganizationId: organizationId,
            ),
          )),
          onOpenTasks: (organizationId) =>
              Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => BusinessHub(
              initialTab: 3,
              initialOrganizationId: organizationId,
            ),
          )),
          onOpenTools: (organizationId) =>
              Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => BusinessHub(
              initialTab: 4,
              initialOrganizationId: organizationId,
            ),
          )),
        ),
      if (!isAdmin && _hasBusinessAccess && !_ownsBusiness)
        'business': const BusinessHub(),
      'contacts': _contacts(),
      'profile': const Profile(),
      if (!isAdmin && _hasSchoolAccess && _ownsSchool)
        'school': SchoolOwnerDashboard(
          apiCall: (String method, String path,
                  [Map<String, dynamic>? body]) =>
              app.api.call(method, path, body),
          currentUserId:
              (app.user?['id'] ?? app.user?['_id'] ?? '').toString(),
          onManage: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const SchoolWorkspacePage(),
          )),
          onViewReceipts: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const SchoolWorkspacePage(initialSection: 8),
            ),
          ),
          onViewStudents: (schoolId) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SchoolWorkspacePage(
                initialSection: 5, initialSchoolId: schoolId,
              ),
            ),
          ),
          onViewAttendance: (schoolId) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SchoolWorkspacePage(
                initialSection: 6, initialSchoolId: schoolId,
              ),
            ),
          ),
          onViewFees: (schoolId) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SchoolWorkspacePage(
                initialSection: 2, initialSchoolId: schoolId,
              ),
            ),
          ),
          onViewMembers: (schoolId) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SchoolWorkspacePage(
                initialSection: 3, initialSchoolId: schoolId,
              ),
            ),
          ),
          onViewMessages: (schoolId) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SchoolWorkspacePage(
                initialSection: 0, initialSchoolId: schoolId,
              ),
            ),
          ),
          onViewAcademics: (schoolId) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SchoolWorkspacePage(
                initialSection: 7, initialSchoolId: schoolId,
              ),
            ),
          ),
        ),
      if (!isAdmin && _hasSchoolAccess && !_ownsSchool)
        'school': const SchoolWorkspacePage(),
      if (isAdmin) 'admin': const AdminDashboard(),
    };
    return Scaffold(
      // Keep Business discoverable from the primary chat screen as well as the
      // dedicated bottom-navigation tab. This is especially helpful on web,
      // where users may overlook the fifth navigation destination.
      // Workspace creation is available to every ordinary account, even
      // before it has a business or school membership. Dashboard tabs remain
      // membership-gated; this launcher is only an entry point to the existing
      // creation/join flows and does not grant elevated permissions.
      floatingActionButton: !isAdmin && activeDestination == 'chats'
          ? FloatingActionButton.extended(
              heroTag: 'open-workspace-options',
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                builder: (sheetContext) => SafeArea(
                  child: Wrap(
                    children: [
                      const ListTile(
                        title: Text('Your workspaces'),
                        subtitle: Text(
                          'Create a workspace or open one you already belong to.',
                        ),
                      ),
                      ListTile(
                        leading: const Icon(Icons.business_center_outlined),
                        title: const Text('Business workspace'),
                        subtitle: Text(
                          _hasBusinessAccess
                              ? 'Open your business workspace'
                              : 'Create a business workspace',
                        ),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          if (_hasBusinessAccess &&
                              destinationKeys.contains('business')) {
                            setState(
                              () => tab = destinationKeys.indexOf('business'),
                            );
                          } else {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const BusinessHub(),
                              ),
                            );
                          }
                        },
                      ),
                      ListTile(
                        leading: const Icon(Icons.school_outlined),
                        title: const Text('School workspace'),
                        subtitle: Text(
                          _hasSchoolAccess
                              ? 'Open your school workspace'
                              : 'Submit a school workspace request',
                        ),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          if (_hasSchoolAccess &&
                              destinationKeys.contains('school')) {
                            setState(
                              () => tab = destinationKeys.indexOf('school'),
                            );
                          } else {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const SchoolWorkspacePage(),
                              ),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
              icon: const Icon(Icons.workspaces_outline),
              label: const Text('Workspaces'),
            )
          : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      appBar: activeDestination == 'school' &&
              _hasSchoolAccess &&
              !_ownsSchool
          ? null
          : AppBar(
        toolbarHeight: 64,
        titleSpacing: 16,
        title: Row(
          children: [
            const Icon(Icons.forum_rounded, size: 23),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                activeDestination == 'chats' && showMemoriesInChats
                    ? 'Memories'
                    : titles[activeDestination]!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          // Keep customer store discovery visible in the primary app bar.
          // Do not make this essential customer journey depend on the overflow menu.
          if (!isAdmin)
            IconButton(
              tooltip: 'Explore stores',
              icon: const Icon(Icons.storefront_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const StoreDirectoryPage(),
                ),
              ),
            ),
          PopupMenuButton<String>(
            tooltip: 'More actions',
            icon: const Icon(Icons.more_vert),
            onSelected: (action) {
              switch (action) {
                case 'logout':
                  context.read<AppState>().logout();
                  break;
                case 'business':
                  if (destinationKeys.contains('business')) {
                    setState(() => tab = destinationKeys.indexOf('business'));
                  }
                  break;
                case 'explore_stores':
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const StoreDirectoryPage(),
                  ));
                  break;
                case 'payments':
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const PaymentHistory(),
                    ),
                  );
                  break;
                case 'qr':
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const MerchantQrScannerPage(),
                    ),
                  );
                  break;
                case 'select_all':
                  setState(() {
                    selectedConversationIds
                      ..clear()
                      ..addAll(chats
                          .whereType<Map>()
                          .map((c) => c['_id'].toString()));
                  });
                  break;
                case 'delete_selected':
                  _deleteSelectedConversations();
                  break;
                case 'cancel_selection':
                  setState(() {
                    selectingChats = false;
                    selectedConversationIds.clear();
                  });
                  break;
                case 'select_chats':
                  setState(() => selectingChats = true);
                  break;
                case 'refresh_chats':
                  loadChats();
                  break;
                case 'refresh_memories':
                  loadMemories();
                  break;
                case 'new_group':
                  _newGroup();
                  break;
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'logout',
                child: ListTile(
                  leading: Icon(Icons.logout),
                  title: Text('Log out'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              if (destinationKeys.contains('business') &&
                  activeDestination != 'business')
                const PopupMenuItem(
                  value: 'business',
                  child: ListTile(
                    leading: Icon(Icons.business_center_outlined),
                    title: Text('Business workspace'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              if (!isAdmin)
                const PopupMenuItem(
                  value: 'explore_stores',
                  child: ListTile(
                    leading: Icon(Icons.storefront_outlined),
                    title: Text('Explore stores'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              if (!isAdmin)
                const PopupMenuItem(
                  value: 'payments',
                  child: ListTile(
                    leading: Icon(Icons.account_balance_wallet_outlined),
                    title: Text('Payment history'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              if (!isAdmin)
                const PopupMenuItem(
                  value: 'qr',
                  child: ListTile(
                    leading: Icon(Icons.qr_code_scanner),
                    title: Text('Pay by QR'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              if (activeDestination == 'chats' &&
                  !showMemoriesInChats &&
                  selectingChats) ...[
                const PopupMenuItem(
                  value: 'select_all',
                  child: ListTile(
                    leading: Icon(Icons.select_all),
                    title: Text('Select all conversations'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'delete_selected',
                  enabled: selectedConversationIds.isNotEmpty,
                  child: const ListTile(
                    leading: Icon(Icons.delete_outline),
                    title: Text('Delete selected'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'cancel_selection',
                  child: ListTile(
                    leading: Icon(Icons.close),
                    title: Text('Cancel selection'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ] else if (activeDestination == 'chats' &&
                  !showMemoriesInChats) ...[
                const PopupMenuItem(
                  value: 'select_chats',
                  child: ListTile(
                    leading: Icon(Icons.checklist),
                    title: Text('Select conversations'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'refresh_chats',
                  child: ListTile(
                    leading: Icon(Icons.refresh),
                    title: Text('Refresh chats'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
              if (activeDestination == 'chats' && showMemoriesInChats)
                const PopupMenuItem(
                  value: 'refresh_memories',
                  child: ListTile(
                    leading: Icon(Icons.refresh),
                    title: Text('Refresh memories'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              if (activeDestination == 'contacts')
                const PopupMenuItem(
                  value: 'new_group',
                  child: ListTile(
                    leading: Icon(Icons.group_add),
                    title: Text('Create group'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
            ],
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(children: [
        if (offlineDataMode || app.api.offlineDataMode)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: const Row(children: [
              Icon(Icons.cloud_off_outlined, size: 18),
              SizedBox(width: 8),
              Expanded(
                  child: Text(
                'Offline mode — showing saved data. New changes need a connection to sync.',
                style: TextStyle(fontSize: 12),
              )),
            ]),
          ),
        Expanded(
          child: IndexedStack(
            index: selectedTab,
            children: destinationKeys.map((key) => pagesByKey[key]!).toList(),
          ),
        ),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedTab,
        onDestinationSelected: (i) {
          setState(() {
            tab = i;
            if (i == 0) showMemoriesInChats = false;
          });
          if (i == 0) loadChats();
        },
        destinations: destinationKeys.map((key) {
          switch (key) {
            case 'business':
              return const NavigationDestination(
                icon: Icon(Icons.business_center_outlined), label: 'Business');
            case 'contacts':
              return const NavigationDestination(
                icon: Icon(Icons.people_outline), label: 'Contacts');
            case 'profile':
              return const NavigationDestination(
                icon: Icon(Icons.person_outline), label: 'Profile');
            case 'school':
              return const NavigationDestination(
                icon: Icon(Icons.school_outlined), label: 'School');
            case 'admin':
              return const NavigationDestination(
                icon: Icon(Icons.admin_panel_settings_outlined), label: 'Admin');
            default:
              return const NavigationDestination(
                icon: Icon(Icons.chat_bubble_outline), label: 'Chats');
          }
        }).toList(),
      ),
    );
  }

  Widget _homePager(
      {required int page,
      required int total,
      required VoidCallback previous,
      required VoidCallback next}) {
    final pages = total == 0 ? 0 : (total / _homePageSize).ceil();
    if (pages <= 1) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(children: [
        Expanded(child: Text('Page $page of $pages · $total records')),
        IconButton(
            tooltip: 'Previous page',
            onPressed: page > 1 ? previous : null,
            icon: const Icon(Icons.chevron_left)),
        IconButton(
            tooltip: 'Next page',
            onPressed: page < pages ? next : null,
            icon: const Icon(Icons.chevron_right)),
      ]),
    );
  }

  Future<void> _removeConversationFromDesktop(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Remove conversation?'),
        content: const Text(
            'This hides the conversation from your chat list only. Other participants keep their copies.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Delete for me')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => chats
        .removeWhere((item) => item is Map && item['_id']?.toString() == id));
    try {
      await app.api.call('POST', '/api/conversations/delete', {
        'conversationIds': [id]
      });
      await loadChats();
    } catch (error) {
      await loadChats();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Could not remove conversation: ${friendlyErrorMessage(error)}')));
    }
  }

  Widget _chatHub() {
    return Column(
      children: [
        _sparksStrip(),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: SegmentedButton<bool>(
            segments: const [
              ButtonSegment<bool>(
                value: false,
                icon: Icon(Icons.chat_bubble_outline),
                label: Text('Chats'),
              ),
              ButtonSegment<bool>(
                value: true,
                icon: Icon(Icons.auto_awesome_outlined),
                label: Text('Memories'),
              ),
            ],
            selected: {showMemoriesInChats},
            onSelectionChanged: (selection) {
              final showMemories = selection.first;
              setState(() => showMemoriesInChats = showMemories);
              if (showMemories) {
                loadMemories();
              } else {
                loadChats();
              }
            },
          ),
        ),
        Expanded(
          child: showMemoriesInChats ? _memories() : _chats(),
        ),
      ],
    );
  }

  Widget _chats() {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (chatsError != null) {
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(chatsError!, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        AsyncActionButton(
            label: 'Retry chats', icon: Icons.refresh, onPressed: loadChats)
      ]));
    }
    if (chats.isEmpty) {
      return const Empty(
          icon: Icons.forum_outlined,
          title: 'No conversations',
          subtitle:
              'Your conversations will appear here when you start chatting.');
    }
    return RefreshIndicator(
      onRefresh: loadChats,
      child: ListView.builder(
        itemCount: chats.length + 1,
        itemBuilder: (_, i) {
          if (i == chats.length) {
            return _homePager(
              page: chatPage,
              total: chatTotal,
              previous: () {
                setState(() => chatPage--);
                loadChats();
              },
              next: () {
                setState(() => chatPage++);
                loadChats();
              },
            );
          }
          final c = Map<String, dynamic>.from(chats[i]);
          // Use the same ID/email-aware peer resolver as the conversation header.
          // Older API payloads can expose participant IDs as either id or _id.
          final title = c['type'] == 'group'
              ? (c['title'] ?? 'Group').toString()
              : (conversationPeerName(c, app.user) ?? 'Unknown user')
                  .toString();
          final last = c['lastMessage'];
          final preview = last is Map
              ? (last['text'] ?? 'Start chatting').toString()
              : 'Start chatting';
          final id = c['_id']?.toString() ?? '';
          final selected = selectedConversationIds.contains(id);
          return Dismissible(
            key: ValueKey('conversation-swipe-$id'),
            direction: id.isEmpty || !_useSwipeToDelete(context)
                ? DismissDirection.none
                : DismissDirection.startToEnd,
            background: Container(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.only(left: 20),
              color: Theme.of(context).colorScheme.errorContainer,
              child: Icon(Icons.delete_outline,
                  color: Theme.of(context).colorScheme.onErrorContainer),
            ),
            confirmDismiss: (_) async =>
                await showDialog<bool>(
                  context: context,
                  builder: (dialog) => AlertDialog(
                    title: const Text('Remove conversation?'),
                    content: const Text(
                        'This hides the conversation from your chat list only. Other participants keep their copies.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dialog, false),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: () => Navigator.pop(dialog, true),
                          child: const Text('Delete for me')),
                    ],
                  ),
                ) ??
                false,
            onDismissed: (_) async {
              setState(() => chats.removeWhere(
                  (item) => item is Map && item['_id']?.toString() == id));
              try {
                await app.api.call('POST', '/api/conversations/delete', {
                  'conversationIds': [id]
                });
                await loadChats();
              } catch (error) {
                await loadChats();
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(
                        'Could not remove conversation: ${friendlyErrorMessage(error)}')));
              }
            },
            child: ListTile(
              leading: selectingChats
                  ? Checkbox(
                      value: selected,
                      onChanged: (_) => _toggleConversationSelection(id))
                  : Builder(builder: (context) {
                      // Group chats use their own image; direct chats use the other
                      // participant's profile image. Tapping opens an enlarged viewer.
                      final image = c['type'] == 'group'
                          ? _conversationGroupImage(c)
                          : _conversationProfileImage(c, app.user);
                      return GestureDetector(
                        onTap: () => _showExpandedAvatar(
                          name: title,
                          imageUrl: image ?? '',
                        ),
                        child: CircleAvatar(
                          foregroundImage:
                              image == null ? null : NetworkImage(image),
                          child: Text(
                              title.isEmpty ? '?' : title[0].toUpperCase()),
                        ),
                      );
                    }),
              title: Text(title),
              subtitle: Text(preview),
              trailing: !_useSwipeToDelete(context) && id.isNotEmpty
                  ? IconButton(
                      tooltip: 'Remove conversation',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _removeConversationFromDesktop(id),
                    )
                  : null,
              selected: selected,
              onLongPress: () {
                if (!selectingChats) setState(() => selectingChats = true);
                _toggleConversationSelection(id);
              },
              onTap: () {
                if (selectingChats) {
                  _toggleConversationSelection(id);
                  return;
                }
                Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => Chat(conversation: c)))
                    .then((_) => loadChats());
              },
            ),
          );
        },
      ),
    );
  }

  Future<void> _removeSavedContactFromDesktop(
      Map<String, dynamic> contact) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Remove saved contact?'),
        content: Text(
            'Remove ${contact['name'] ?? 'this contact'} from your saved contacts? Their account and messages will not be deleted.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Remove')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _deleteSavedContact(contact);
  }

  Future<void> _deleteSavedContact(Map<String, dynamic> contact) async {
    final id = contact['id']?.toString() ?? '';
    if (id.isEmpty || _deletingContactIds.contains(id)) return;
    _deletingContactIds.add(id);
    if (mounted) {
      setState(() => savedContacts
          .removeWhere((item) => item is Map && item['id']?.toString() == id));
    }
    try {
      await app.api.call('DELETE', '/api/contacts/$id');
      await loadSavedContacts();
    } catch (error) {
      await loadSavedContacts();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Could not remove contact: ${friendlyErrorMessage(error)}')));
    } finally {
      _deletingContactIds.remove(id);
    }
  }

  Future<void> loadSavedContacts() async {
    if (mounted) setState(() => contactsLoading = true);
    try {
      final result = await app.api
          .call('GET', '/api/contacts?page=$contactsPage&limit=$_homePageSize');
      if (mounted) {
        setState(() {
          savedContacts = List<dynamic>.from(result['contacts'] ?? []);
          contactsTotal =
              (result['total'] as num?)?.toInt() ?? savedContacts.length;
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Could not load contacts: ${friendlyErrorMessage(error)}')));
      }
    } finally {
      if (mounted) setState(() => contactsLoading = false);
    }
  }

  @override
  void dispose() {
    _observedAppState?.removeListener(_onAppStateChanged);
    _phoneSearchDebounce?.cancel();
    super.dispose();
  }

  Future<void> searchPhone([String? query]) async {
    final value = (query ?? phoneQuery).trim();
    if (query != null) phoneQuery = query;
    if (value.replaceAll(RegExp(r'\D'), '').length < 3) {
      if (mounted) {
        setState(() {
          phoneResults = [];
          phoneSearching = false;
        });
      }
      return;
    }
    setState(() => phoneSearching = true);
    try {
      final result = await app.api.call(
          'GET', '/api/contacts/search?q=${Uri.encodeQueryComponent(value)}');
      if (mounted && phoneQuery.trim() == value) {
        setState(
            () => phoneResults = List<dynamic>.from(result['users'] ?? []));
      }
    } catch (error) {
      if (mounted && phoneQuery.trim() == value) {
        setState(() => phoneResults = []);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    } finally {
      if (mounted && phoneQuery.trim() == value) {
        setState(() => phoneSearching = false);
      }
    }
  }

  Future<void> savePhoneContact(String phone) async {
    try {
      await app.api.call('POST', '/api/contacts', {'phone': phone});
      await loadSavedContacts();
      if (mounted) {
        setState(() => phoneResults = []);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Contact saved.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    }
  }

  Future<void> _openUserChat(String userId) async {
    try {
      final result = await app.api.call(
        'POST',
        '/api/conversations/direct',
        {'userId': userId},
      );
      if (!mounted) return;
      final conversation = Map<String, dynamic>.from(result['conversation']);
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => Chat(conversation: conversation)),
      );
      if (mounted) loadChats();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage(error))),
        );
      }
    }
  }

  Future<void> saveUserContact(String userId) async {
    try {
      await app.api.call('POST', '/api/contacts', {'userId': userId});
      await loadSavedContacts();
      if (mounted) {
        // Keep live search results visible so another matching account can be
        // selected without retyping the query.
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Contact saved.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    }
  }

  Future<void> removeSavedContact(Map<String, dynamic> contact) async {
    try {
      await app.api.call('DELETE', '/api/contacts/${contact['id']}');
      await loadSavedContacts();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(error))));
      }
    }
  }

  Widget _contacts() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: TextField(
          keyboardType: TextInputType.phone,
          onChanged: (value) {
            phoneQuery = value;
            _phoneSearchDebounce?.cancel();
            _phoneSearchDebounce = Timer(
              const Duration(milliseconds: 300),
              () => searchPhone(value),
            );
          },
          onSubmitted: (_) => searchPhone(),
          decoration: InputDecoration(
            labelText: 'Find by phone number',
            prefixIcon: const Icon(Icons.phone),
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: 'Search phone number',
              onPressed: phoneSearching ? null : searchPhone,
              icon: phoneSearching
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.search),
            ),
          ),
        ),
      ),
      if (phoneQuery.trim().replaceAll(RegExp(r'\D'), '').length >= 3 &&
          phoneSearching)
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: LinearProgressIndicator(),
        ),
      if (phoneQuery.trim().replaceAll(RegExp(r'\D'), '').length >= 3 &&
          !phoneSearching &&
          phoneResults.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
                'No accounts match that number yet. Keep typing or check the digits.'),
          ),
        ),
      if (phoneResults.isNotEmpty)
        SizedBox(
          height: phoneResults.length > 2 ? 144.0 : phoneResults.length * 68.0,
          child: ListView.builder(
            itemCount: phoneResults.length,
            itemBuilder: (_, i) {
              final person = Map<String, dynamic>.from(phoneResults[i]);
              final name = person['name']?.toString() ?? 'Chatify user';
              return ListTile(
                dense: true,
                leading: CircleAvatar(
                  foregroundImage: (person['profileImage'] is String &&
                          (person['profileImage'] as String)
                              .startsWith('https://'))
                      ? NetworkImage(person['profileImage'] as String)
                      : null,
                  child: Text(name.isEmpty ? '?' : name[0].toUpperCase()),
                ),
                title: Text(name),
                subtitle: Text(person['phone']?.toString() ?? ''),
                trailing: IconButton(
                  tooltip: 'Save contact',
                  icon: const Icon(Icons.person_add_alt_1),
                  onPressed: () => savePhoneContact(
                    person['phone']?.toString() ?? phoneQuery,
                  ),
                ),
              );
            },
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: TextField(
          onChanged: search,
          decoration: const InputDecoration(
            labelText: 'Search by user name or email',
            prefixIcon: Icon(Icons.person_search),
            border: OutlineInputBorder(),
          ),
        ),
      ),
      if (contactQuery.trim().length >= 2)
        SizedBox(
          height: 156,
          child: usersLoading
              ? const Center(child: CircularProgressIndicator())
              : usersError != null
                  ? Center(child: Text(usersError!))
                  : users.isEmpty
                      ? Center(
                          child: Text(
                            'No registered users match “${contactQuery.trim()}”.',
                            textAlign: TextAlign.center,
                          ),
                        )
                      : ListView.builder(
                          itemCount: users.length,
                          itemBuilder: (_, i) {
                            final user = Map<String, dynamic>.from(users[i]);
                            final name = user['name']?.toString() ?? 'User';
                            final userId = user['_id']?.toString() ??
                                user['id']?.toString() ??
                                '';
                            return ListTile(
                              dense: true,
                              leading: const Icon(Icons.person_outline),
                              title: Text(name),
                              subtitle: Text(user['email']?.toString() ?? ''),
                              onTap: userId.isEmpty
                                  ? null
                                  : () => _openUserChat(userId),
                              trailing: Wrap(
                                spacing: 0,
                                children: [
                                  IconButton(
                                    tooltip: 'Save contact',
                                    icon: const Icon(Icons.person_add_alt_1),
                                    onPressed: userId.isEmpty
                                        ? null
                                        : () => saveUserContact(userId),
                                  ),
                                  IconButton(
                                    tooltip: 'Chat now',
                                    icon: const Icon(Icons.chat_bubble_outline),
                                    onPressed: userId.isEmpty
                                        ? null
                                        : () => _openUserChat(userId),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: Row(
          children: [
            const Expanded(
              child: Text(
                'Saved contacts',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
            IconButton(
              tooltip: 'Refresh contacts',
              onPressed: loadSavedContacts,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
      ),
      Expanded(
        child: contactsLoading
            ? const Center(child: CircularProgressIndicator())
            : savedContacts.isEmpty
                ? const Empty(
                    icon: Icons.contacts_outlined,
                    title: 'No saved contacts',
                    subtitle:
                        'Search for a registered phone number or user name and save it here.',
                  )
                : ListView.builder(
                    itemCount: savedContacts.length + 1,
                    itemBuilder: (_, i) {
                      if (i == savedContacts.length) {
                        return _homePager(
                          page: contactsPage,
                          total: contactsTotal,
                          previous: () {
                            setState(() => contactsPage--);
                            loadSavedContacts();
                          },
                          next: () {
                            setState(() => contactsPage++);
                            loadSavedContacts();
                          },
                        );
                      }
                      final contact =
                          Map<String, dynamic>.from(savedContacts[i]);
                      final name = contact['name']?.toString() ?? 'Contact';
                      return Dismissible(
                        key: ValueKey('saved-contact-' +
                            (contact['id']?.toString() ?? 'unknown')),
                        direction: _useSwipeToDelete(context)
                            ? DismissDirection.startToEnd
                            : DismissDirection.none,
                        background: Container(
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.only(left: 20),
                          color: Theme.of(context).colorScheme.errorContainer,
                          child: Icon(Icons.person_remove_outlined,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onErrorContainer),
                        ),
                        confirmDismiss: (_) async =>
                            await showDialog<bool>(
                              context: context,
                              builder: (dialog) => AlertDialog(
                                title: const Text('Remove saved contact?'),
                                content: Text(
                                    'Remove ${contact['name'] ?? 'this contact'} from your saved contacts? Their account and messages will not be deleted.'),
                                actions: [
                                  TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dialog, false),
                                      child: const Text('Cancel')),
                                  FilledButton(
                                      onPressed: () =>
                                          Navigator.pop(dialog, true),
                                      child: const Text('Remove')),
                                ],
                              ),
                            ) ??
                            false,
                        onDismissed: (_) async {
                          await _deleteSavedContact(contact);
                        },
                        child: ListTile(
                          leading: CircleAvatar(
                            foregroundImage:
                                (contact['profileImage'] is String &&
                                        (contact['profileImage'] as String)
                                            .startsWith('https://'))
                                    ? NetworkImage(
                                        contact['profileImage'] as String)
                                    : null,
                            child: Text(
                                name.isEmpty ? '?' : name[0].toUpperCase()),
                          ),
                          title: Text(name),
                          trailing: !_useSwipeToDelete(context)
                              ? IconButton(
                                  tooltip: 'Remove saved contact',
                                  icon:
                                      const Icon(Icons.person_remove_outlined),
                                  onPressed: () =>
                                      _removeSavedContactFromDesktop(contact),
                                )
                              : null,
                          subtitle: Text([
                            if ((contact['phone']?.toString() ?? '').isNotEmpty)
                              'Phone: ${contact['phone']}',
                            if ((contact['email']?.toString() ?? '').isNotEmpty)
                              'Email: ${contact['email']}',
                          ].join('\n')),
                          onTap: () async {
                            try {
                              final result = await app.api.call(
                                'POST',
                                '/api/conversations/direct',
                                {'userId': contact['userId']},
                              );
                              if (!mounted) return;
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => Chat(
                                    conversation: Map<String, dynamic>.from(
                                      result['conversation'],
                                    ),
                                  ),
                                ),
                              ).then((_) => loadChats());
                            } catch (error) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content:
                                          Text(friendlyErrorMessage(error))),
                                );
                              }
                            }
                          },
                        ),
                      );
                    },
                  ),
      ),
    ]);
  }

  Widget _memories() {
    if (memoriesLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (memoriesError != null) {
      return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(memoriesError!, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        AsyncActionButton(
            label: 'Retry memories',
            icon: Icons.refresh,
            onPressed: loadMemories)
      ]));
    }
    if (memories.isEmpty) {
      return const Empty(
          icon: Icons.auto_awesome,
          title: 'No memories saved',
          subtitle: 'Save useful events, tasks, places and payments.');
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: memories.length + 1,
      itemBuilder: (_, i) {
        if (i == memories.length) {
          return _homePager(
            page: memoryPage,
            total: memoryTotal,
            previous: () {
              setState(() => memoryPage--);
              loadMemories();
            },
            next: () {
              setState(() => memoryPage++);
              loadMemories();
            },
          );
        }
        final memory = Map<String, dynamic>.from(memories[i]);
        final memoryDate = DateTime.tryParse(memory['date']?.toString() ?? '');
        return Dismissible(
            key: ValueKey(memory['_id']),
            direction: _useSwipeToDelete(context)
                ? DismissDirection.startToEnd
                : DismissDirection.none,
            background: Container(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.only(left: 20),
                color: Theme.of(context).colorScheme.errorContainer,
                child: Icon(Icons.delete_outline,
                    color: Theme.of(context).colorScheme.onErrorContainer)),
            confirmDismiss: (_) async =>
                await showDialog<bool>(
                  context: context,
                  builder: (dialog) => AlertDialog(
                    title: const Text('Delete saved memory?'),
                    content: Text(
                        'Delete “${memory['title'] ?? 'Memory'}” from your saved memories?'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dialog, false),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: () => Navigator.pop(dialog, true),
                          child: const Text('Delete')),
                    ],
                  ),
                ) ??
                false,
            onDismissed: (_) async {
              // Dismissible requires the item to leave the backing list immediately;
              // otherwise Flutter can report that a dismissed widget is still in the tree.
              if (mounted) {
                setState(() {
                  memories.removeWhere((item) =>
                      item is Map &&
                      item['_id']?.toString() == memory['_id']?.toString());
                });
              }
              await _deleteMemory(memory['_id']?.toString() ?? '',
                  alreadyRemoved: true);
            },
            child: Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      memory['title']?.toString() ?? 'Memory',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if ((memory['personName']?.toString() ?? '')
                        .trim()
                        .isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('With ${memory['personName']}'),
                      ),
                    if ((memory['description']?.toString() ?? '')
                        .trim()
                        .isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(memory['description'].toString()),
                      ),
                    if (memoryDate != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          'Date: ${DateFormat.yMMMd().format(memoryDate.toLocal())}',
                        ),
                      ),
                    if ((memory['time']?.toString() ?? '').trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text('Time: ${memory['time']}'),
                      ),
                    if ((memory['location']?.toString() ?? '')
                        .trim()
                        .isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text('Place: ${memory['location']}'),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 4,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (memory['conversationId'] != null)
                          TextButton.icon(
                            onPressed: () => _openMemoryConversation(memory),
                            icon: const Icon(Icons.chat_bubble_outline),
                            label: const Text('Open conversation'),
                          ),
                        TextButton.icon(
                          onPressed: () => _toggleMemoryCompleted(memory),
                          icon: Icon(memory['completed'] == true
                              ? Icons.undo
                              : Icons.check_circle_outline),
                          label: Text(memory['completed'] == true
                              ? 'Restore'
                              : 'Mark complete'),
                        ),
                        IconButton(
                          tooltip: 'Delete saved memory',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _deleteMemoryCard(memory),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ));
      },
    );
  }

  Future<void> _newGroup() async {
    final title = TextEditingController();
    final emails = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Create group'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: title,
                decoration: const InputDecoration(labelText: 'Group name')),
            TextField(
                controller: emails,
                keyboardType: TextInputType.emailAddress,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(
                    labelText: 'Member emails',
                    helperText: 'Separate addresses with commas or new lines')),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              try {
                final memberEmails = emails.text
                    .split(RegExp(r'[,;\n]'))
                    .map((value) => value.trim().toLowerCase())
                    .where((value) => value.isNotEmpty)
                    .toSet();
                if (memberEmails.isEmpty) {
                  throw Exception('Enter at least one member email');
                }
                final memberIds = <String>[];
                for (final memberEmail in memberEmails) {
                  final result = await app.api.call('GET',
                      '/api/users/search?q=${Uri.encodeQueryComponent(memberEmail)}');
                  final found = List<dynamic>.from(result['users'] ?? []);
                  final match = found.where((user) =>
                      user is Map &&
                      user['email']?.toString().toLowerCase() == memberEmail);
                  if (match.isEmpty) {
                    throw Exception('No account found for $memberEmail');
                  }
                  memberIds.add(match.first['_id'].toString());
                }
                final created =
                    await app.api.call('POST', '/api/conversations/group', {
                  'title': title.text.trim(),
                  'memberIds': memberIds,
                });
                if (dialog.mounted) Navigator.pop(dialog);
                if (!mounted) return;
                Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => Chat(
                          conversation: Map<String, dynamic>.from(
                              created['conversation'])),
                    ));
              } catch (error) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(friendlyErrorMessage(error))));
                }
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    title.dispose();
    emails.dispose();
  }
}

// Consistent empty-state message for screens that have no records to display yet.
class Empty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  const Empty({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                height: 84,
                width: 84,
                decoration: BoxDecoration(
                  color: const Color(0xFFDDF5F2),
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Icon(
                  icon,
                  size: 38,
                  color: const Color(0xFF087F8C),
                ),
              ),
              const SizedBox(height: 22),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontSize: 21,
                      letterSpacing: -0.4,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: const Color(0xFF68788D),
                      height: 1.55,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Displays payment requests and their current statuses for the signed-in user.
