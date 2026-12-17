part of '../../../main.dart';

class _SparkVideoThumbnail extends StatefulWidget {
  final String url;
  final VoidCallback? onTap;
  const _SparkVideoThumbnail({required this.url, this.onTap});

  @override
  State<_SparkVideoThumbnail> createState() => _SparkVideoThumbnailState();
}

class _SparkVideoThumbnailState extends State<_SparkVideoThumbnail> {
  VideoPlayerController? _controller;

  @override
  void initState() {
    super.initState();
    final controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _controller = controller;
    controller.initialize().then((_) {
      if (mounted) setState(() {});
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: const Center(child: Icon(Icons.videocam_outlined)),
      );
    }
    final ratio = controller.value.aspectRatio;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: ratio > 0 ? 50 * ratio : 50,
          height: 50,
          child: VideoPlayer(controller),
        ),
      ),
    );
  }
}

class _SparkGlitter extends StatefulWidget {
  final Color color;
  final bool animate;

  const _SparkGlitter({super.key, required this.color, required this.animate});

  @override
  State<_SparkGlitter> createState() => _SparkGlitterState();
}

class _SparkGlitterState extends State<_SparkGlitter>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      _controller.repeat();
    } else {
      _controller.value = .25;
    }
  }

  @override
  void didUpdateWidget(covariant _SparkGlitter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate == oldWidget.animate) return;
    if (widget.animate) {
      _controller.repeat();
    } else {
      _controller.stop();
      _controller.value = .25;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _SparkGlitterPainter(
          progress: _controller.value,
          color: widget.color,
        ),
        child: const SizedBox.expand(),
      );
}

class _SparkGlitterPainter extends CustomPainter {
  final double progress;
  final Color color;

  static const _stars = <(double, double, double, double)>[
    (.08, .12, 5, .0),
    (.34, .05, 3, .4),
    (.83, .08, 5, .2),
    (.96, .31, 3, .7),
    (.93, .79, 5, .3),
    (.72, .96, 3, .8),
    (.26, .95, 5, .5),
    (.05, .71, 3, .1),
    (.04, .42, 4, .6),
  ];

  const _SparkGlitterPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    for (final (x, y, radius, phase) in _stars) {
      final twinkle =
          .25 + .5 * (0.5 + .5 * math.sin((progress + phase) * math.pi * 2));
      final paint = Paint()..color = color.withValues(alpha: twinkle);
      final center = Offset(size.width * x, size.height * y);
      final path = Path()
        ..moveTo(center.dx, center.dy - radius)
        ..lineTo(center.dx + radius * .24, center.dy - radius * .24)
        ..lineTo(center.dx + radius, center.dy)
        ..lineTo(center.dx + radius * .24, center.dy + radius * .24)
        ..lineTo(center.dx, center.dy + radius)
        ..lineTo(center.dx - radius * .24, center.dy + radius * .24)
        ..lineTo(center.dx - radius, center.dy)
        ..lineTo(center.dx - radius * .24, center.dy - radius * .24)
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SparkGlitterPainter oldDelegate) =>
      progress != oldDelegate.progress || color != oldDelegate.color;
}

class _SparkStatusViewer extends StatefulWidget {
  final List<Map<String, dynamic>> items;
  final int initialIndex;
  final ValueChanged<Map<String, dynamic>> onViewed;
  final Future<void> Function(Map<String, dynamic>) onDelete;

  const _SparkStatusViewer({
    required this.items,
    this.initialIndex = 0,
    required this.onViewed,
    required this.onDelete,
  });

  @override
  State<_SparkStatusViewer> createState() => _SparkStatusViewerState();
}

class _SparkStatusViewerState extends State<_SparkStatusViewer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  )..addStatusListener(_onProgressStatus);
  VideoPlayerController? _video;
  int _index = 0;
  bool _paused = false;
  bool _mediaError = false;
  bool _initialLoadStarted = false;
  int _loadGeneration = 0;
  int? _loadingIndex;
  bool _playbackActionPending = false;
  bool _longPressStarted = false;
  bool _longPressPausedVideo = false;
  bool _closing = false;
  bool _deletePending = false;
  final Map<VideoPlayerController, Future<void>> _controllerDisposals = {};

  Map<String, dynamic> get _item => widget.items[_index];

  Future<void> _confirmDeleteSpark() async {
    if (_deletePending) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this Spark?'),
        content: const Text(
          'This removes your Spark for everyone who could view it. This cannot be undone.',
        ),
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
    if (confirmed != true || !mounted || _deletePending) return;
    setState(() => _deletePending = true);
    try {
      await widget.onDelete(_item);
    } finally {
      if (mounted) setState(() => _deletePending = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _index = widget.items.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.items.length - 1);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // MediaQuery is available here, and the guard prevents rebuilds from
    // restarting playback or creating duplicate video controllers.
    if (_initialLoadStarted) return;
    _initialLoadStarted = true;
    unawaited(_loadItem());
  }

  void _onProgressStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_paused) _advance(1);
  }

  Future<void> _loadItem() async {
    // A dialog route can briefly build without an inherited MediaQuery in
    // widget tests or unusual embedding contexts. Treat that as animations
    // enabled instead of aborting media loading before the video controller is
    // created.
    final disableAnimations =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final itemIndex = _index;
    if (_loadingIndex == itemIndex) return;
    final generation = ++_loadGeneration;
    _loadingIndex = itemIndex;
    _progress.stop();
    _progress.value = 0;
    // Capture the item and detach the previous controller before awaiting.
    // Awaiting a nullable dispose future even when there is no controller
    // yields before the first controller is created, which can leave a newly
    // opened viewer without media during short route transitions.
    final item = _item;
    final previousVideo = _video;
    _video = null;
    _mediaError = false;
    _paused = false;
    if (previousVideo != null) {
      await _releaseVideo(previousVideo);
      if (!mounted || generation != _loadGeneration || itemIndex != _index) {
        return;
      }
    }
    if (!mounted || generation != _loadGeneration || itemIndex != _index) {
      return;
    }
    widget.onViewed(item);
    if (item['mediaType'] == 'video') {
      final url = item['mediaUrl']?.toString() ?? '';
      if (!url.startsWith('https://')) {
        _loadingIndex = null;
        if (mounted) setState(() => _mediaError = true);
        return;
      }
      final controller = VideoPlayerController.networkUrl(Uri.parse(url));
      _video = controller;
      try {
        await controller.initialize();
        if (!mounted ||
            generation != _loadGeneration ||
            itemIndex != _index ||
            _video != controller) {
          await _releaseVideo(controller);
          return;
        }
        controller.addListener(_onVideoUpdate);
        setState(() {});
        await _playVideo(controller);
      } catch (_) {
        if (mounted && _video == controller) {
          setState(() => _mediaError = true);
        }
      } finally {
        if (generation == _loadGeneration && _loadingIndex == itemIndex) {
          _loadingIndex = null;
        }
      }
      return;
    }
    _loadingIndex = null;
    if (!disableAnimations) _progress.forward();
  }

  Future<void> _playVideo(VideoPlayerController controller) async {
    if (!controller.value.isInitialized || controller.value.isPlaying) return;
    try {
      await controller.play();
    } catch (_) {
      // Browser autoplay policies may require the user's direct gesture.
      if (mounted && _video == controller) setState(() {});
    }
  }

  Future<void> _pauseVideo(VideoPlayerController controller) async {
    if (!controller.value.isInitialized || !controller.value.isPlaying) return;
    try {
      await controller.pause();
    } catch (_) {
      if (mounted && _video == controller) setState(() {});
    }
  }

  Future<void> _releaseVideo(VideoPlayerController controller) =>
      _controllerDisposals.putIfAbsent(controller, () {
        controller.removeListener(_onVideoUpdate);
        return controller.dispose();
      });

  void _onVideoUpdate() {
    final controller = _video;
    if (controller == null || !controller.value.isInitialized) return;
    if (controller.value.hasError) {
      if (mounted) setState(() => _mediaError = true);
    } else if (controller.value.position >= controller.value.duration &&
        controller.value.duration > Duration.zero) {
      _advance(1);
    } else if (mounted) {
      setState(() {});
    }
  }

  void _advance(int amount) {
    if (!mounted || _closing) return;
    final next = _index + amount;
    if (next < 0) return;
    if (next >= widget.items.length) {
      unawaited(_closeViewer());
      return;
    }
    setState(() => _index = next);
    _loadItem();
  }

  Future<void> _closeViewer() async {
    if (_closing) return;
    _closing = true;
    ++_loadGeneration;
    final controller = _video;
    _video = null;
    final release = controller == null ? null : _releaseVideo(controller);
    if (mounted) Navigator.of(context).pop();
    if (release != null) await release;
  }

  void _togglePause() {
    if (_playbackActionPending) return;
    final video = _video;
    if (video != null && video.value.isInitialized) {
      _playbackActionPending = true;
      if (video.value.isPlaying && !_paused) {
        setState(() => _paused = true);
        unawaited(_pauseVideo(video).whenComplete(() {
          _playbackActionPending = false;
        }));
      } else {
        setState(() => _paused = false);
        unawaited(_playVideo(video).whenComplete(() {
          _playbackActionPending = false;
        }));
      }
    } else if (_paused) {
      setState(() => _paused = false);
      _progress.forward();
    } else {
      _progress.stop();
      setState(() => _paused = true);
    }
  }

  void _onContentTap() {
    if (_item['mediaType'] == 'video') {
      if (_mediaError) {
        _loadItem();
      } else {
        _togglePause();
      }
      return;
    }
    _advance(1);
  }

  double _currentProgress() {
    final video = _video;
    if (video != null &&
        video.value.isInitialized &&
        video.value.duration > Duration.zero) {
      return (video.value.position.inMilliseconds /
              video.value.duration.inMilliseconds)
          .clamp(0.0, 1.0);
    }
    return _progress.value;
  }

  Future<void> _retryVideo() async {
    final controller = _video;
    if (controller == null) return;
    try {
      await _playVideo(controller);
      if (mounted) setState(() => _mediaError = false);
    } catch (_) {
      if (mounted) setState(() => _mediaError = true);
    }
  }

  Widget _sparkContent() {
    final type = _item['mediaType']?.toString();
    final url = _item['mediaUrl']?.toString() ?? '';
    if (type == 'image') {
      if (url.startsWith('data:image/')) {
        return Image.memory(
          base64Decode(url.split(',').last),
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => _mediaUnavailable(),
        );
      }
      if (url.startsWith('https://')) {
        return Image.network(
          url,
          fit: BoxFit.contain,
          loadingBuilder: (context, child, progress) => progress == null
              ? child
              : const Center(child: CircularProgressIndicator()),
          errorBuilder: (_, __, ___) => _mediaUnavailable(),
        );
      }
      return _mediaUnavailable();
    }
    if (type == 'video') {
      final controller = _video;
      if (_mediaError) return _mediaUnavailable(video: true);
      if (controller == null || !controller.value.isInitialized) {
        return const Center(child: CircularProgressIndicator());
      }
      if (!controller.value.isPlaying && !_paused) {
        return Center(
          child: IconButton.filled(
            tooltip: 'Play Spark video',
            onPressed: _retryVideo,
            icon: const Icon(Icons.play_arrow),
          ),
        );
      }
      return Center(
        child: AspectRatio(
          aspectRatio: controller.value.aspectRatio > 0
              ? controller.value.aspectRatio
              : 16 / 9,
          child: Stack(
            alignment: Alignment.center,
            children: [
              VideoPlayer(controller),
              if (_paused || !controller.value.isPlaying)
                IconButton.filled(
                  tooltip: 'Resume Spark video',
                  onPressed: _togglePause,
                  icon: const Icon(Icons.play_arrow),
                ),
            ],
          ),
        ),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          _item['text']?.toString() ?? '',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 28,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _mediaUnavailable({bool video = false}) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
                video
                    ? Icons.videocam_off_outlined
                    : Icons.broken_image_outlined,
                color: Colors.white70,
                size: 42),
            const SizedBox(height: 10),
            const Text('This Spark media is unavailable.',
                style: TextStyle(color: Colors.white70)),
            if (video)
              TextButton.icon(
                onPressed: () => setState(() {
                  _mediaError = false;
                  _loadItem();
                }),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
          ],
        ),
      );

  @override
  void dispose() {
    ++_loadGeneration;
    _progress.dispose();
    final controller = _video;
    _video = null;
    if (controller != null) unawaited(_releaseVideo(controller));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = _video;
    final duration = DateTime.tryParse(_item['createdAt']?.toString() ?? '');
    final age = duration == null
        ? 'Recently'
        : DateFormat.yMMMd().add_jm().format(duration.toLocal());
    return Material(
      color: Colors.black,
      child: SafeArea(
        child: GestureDetector(
          onLongPressStart: (_) {
            _longPressStarted = true;
            _longPressPausedVideo = !_paused;
            if (_longPressPausedVideo) _togglePause();
          },
          onLongPressEnd: (_) {
            if (_longPressStarted) {
              _longPressStarted = false;
              if (_longPressPausedVideo && _paused) _togglePause();
              _longPressPausedVideo = false;
            }
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(child: _sparkContent()),
              Positioned.fill(
                child: Row(
                  children: [
                    SizedBox(
                      width: MediaQuery.sizeOf(context).width * .24,
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: () => _advance(-1),
                        child: const SizedBox.expand(),
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _onContentTap,
                        child: const SizedBox.expand(),
                      ),
                    ),
                    SizedBox(
                      width: MediaQuery.sizeOf(context).width * .24,
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: () => _advance(1),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ],
                ),
              ),
              if (!MediaQuery.disableAnimationsOf(context))
                Positioned.fill(
                  child: IgnorePointer(
                    child: _SparkGlitter(
                      key: const ValueKey('spark-glitter-overlay'),
                      color: switch (_item['mediaType']) {
                        'image' => const Color(0xFFB8A1FF),
                        'video' => const Color(0xFF7EDBD0),
                        _ => const Color(0xFFF2C66D),
                      },
                      animate: true,
                    ),
                  ),
                ),
              Positioned(
                top: 8,
                left: 10,
                right: 10,
                child: Row(
                  children: [
                    for (var i = 0; i < widget.items.length; i++) ...[
                      if (i > 0) const SizedBox(width: 3),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            minHeight: 3,
                            value: i < _index
                                ? 1
                                : i > _index
                                    ? 0
                                    : _currentProgress(),
                            backgroundColor: Colors.white30,
                            valueColor:
                                const AlwaysStoppedAnimation(Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Positioned(
                top: 24,
                left: 12,
                right: 8,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _item['authorName']?.toString() ?? 'Chatify user',
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700),
                          ),
                          Text(age,
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 12)),
                        ],
                      ),
                    ),
                    if (_item['isMine'] == true)
                      IconButton(
                        tooltip: 'Delete Spark',
                        color: Colors.white,
                        onPressed: _deletePending ? null : _confirmDeleteSpark,
                        icon: _deletePending
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.delete_outline),
                      ),
                    IconButton(
                      tooltip: 'Close Spark viewer',
                      color: Colors.white,
                      onPressed: _closeViewer,
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              if (_item['text']?.toString().isNotEmpty == true &&
                  _item['mediaType'] != null)
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 38,
                  child: Text(
                    _item['text'].toString(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        shadows: [Shadow(blurRadius: 8, color: Colors.black)]),
                  ),
                ),
              if (video != null && video.value.isInitialized)
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 8,
                  child: VideoProgressIndicator(video,
                      allowScrubbing: true,
                      colors: const VideoProgressColors(
                          playedColor: Colors.white,
                          bufferedColor: Colors.white38,
                          backgroundColor: Colors.white24)),
                ),
              if (video != null && video.value.isInitialized && _paused)
                Center(
                  child: IconButton.filled(
                    tooltip: 'Resume Spark video',
                    onPressed: _togglePause,
                    icon: const Icon(Icons.play_arrow),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreateSparkTextDialog extends StatefulWidget {
  const _CreateSparkTextDialog();

  @override
  State<_CreateSparkTextDialog> createState() => _CreateSparkTextDialogState();
}

class _CreateSparkTextDialogState extends State<_CreateSparkTextDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Create a Spark'),
        content: TextField(
          controller: _controller,
          autofocus: true,
          maxLength: 500,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: 'What would you like to share?',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _controller.text.trim()),
            child: const Text('Share Spark'),
          ),
        ],
      );
}

// School workspace uses the shared authenticated API and URL launcher.

// Displays remote images from a small persistent cache first, so previously
// viewed profile, catalogue and attachment images remain available offline.
// Cache only small images to avoid exhausting browser local storage on web.
class OfflineCachedImage extends StatefulWidget {
  final String url;
  final double? width;
  final double? height;
  final BoxFit? fit;
  final Widget Function(BuildContext, Object, StackTrace?)? errorBuilder;

  const OfflineCachedImage(
    this.url, {
    super.key,
    this.width,
    this.height,
    this.fit,
    this.errorBuilder,
  });

  @override
  State<OfflineCachedImage> createState() => _OfflineCachedImageState();
}

class _OfflineCachedImageState extends State<OfflineCachedImage> {
  Uint8List? _bytes;
  bool _loading = true;
  bool _failed = false;

  String get _key {
    var hash = 2166136261;
    for (final unit in widget.url.codeUnits) {
      hash = ((hash ^ unit) * 16777619) & 0xffffffff;
    }
    return 'chatify_image_cache_v1_${hash.toRadixString(16)}';
  }

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  @override
  void didUpdateWidget(covariant OfflineCachedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _bytes = null;
      _loading = true;
      _failed = false;
      _loadImage();
    }
  }

  Future<void> _loadImage() async {
    // Paint the last downloaded copy immediately before attempting a refresh.
    try {
      final prefs = await SharedPreferences.getInstance()
          .timeout(const Duration(seconds: 2));
      final encoded = prefs.getString(_key);
      if (encoded != null && encoded.isNotEmpty) {
        final cached = base64Decode(encoded);
        if (mounted) setState(() => _bytes = cached);
      }
    } catch (_) {
      // Cache is optional; continue to the network without blocking the UI.
    }

    try {
      final uri = Uri.tryParse(widget.url);
      if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
        throw const FormatException('Unsupported image URL');
      }
      final response = await http.get(uri).timeout(const Duration(seconds: 6));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError('Image request failed');
      }
      final bytes = response.bodyBytes;
      // Keep individual entries modest: base64 expands data and web storage is limited.
      if (bytes.isNotEmpty && bytes.length <= 350 * 1024) {
        try {
          final prefs = await SharedPreferences.getInstance()
              .timeout(const Duration(seconds: 2));
          await prefs.setString(_key, base64Encode(bytes));
        } catch (_) {
          // A storage quota or platform plugin issue must not hide the image.
        }
      }
      if (mounted) {
        setState(() {
          _bytes = bytes;
          _loading = false;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = _bytes == null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes != null) {
      return Image.memory(
        bytes,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        gaplessPlayback: true,
        errorBuilder: widget.errorBuilder,
      );
    }
    if (_loading) {
      return SizedBox(
        width: widget.width,
        height: widget.height,
        child: const Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_failed && widget.errorBuilder != null) {
      return widget.errorBuilder!(
          context, StateError('Image unavailable'), StackTrace.current);
    }
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: const Center(child: Icon(Icons.broken_image_outlined)),
    );
  }
}

// Represents a readable API failure so screens can show a useful message instead of raw transport errors.
// Builds a portable PDF receipt from a confirmed school-fee record.
// The authenticated receipt endpoint is checked before this function is called.
