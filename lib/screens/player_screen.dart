import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/song.dart';
import '../providers/player_provider.dart';
import '../theme/app_colors.dart';
import '../utils/app_icons.dart';
import '../utils/io_facade.dart';
import '../widgets/spectrum_visualizer.dart';

/// Icon / label for the current playback mode button.
IconData _modeIcon(PlayMode mode) {
  switch (mode) {
    case PlayMode.sequential:
      return Icons.format_list_numbered;
    case PlayMode.repeatOne:
      return Icons.repeat_one;
    case PlayMode.shuffle:
      return Icons.shuffle;
  }
}

String _modeTooltip(PlayMode mode) {
  switch (mode) {
    case PlayMode.sequential:
      return 'Phát tuần tự — bấm để chuyển sang lặp 1 bài';
    case PlayMode.repeatOne:
      return 'Lặp 1 bài — bấm để chuyển sang phát ngẫu nhiên';
    case PlayMode.shuffle:
      return 'Phát ngẫu nhiên trong thể loại — bấm để quay lại tuần tự';
  }
}

class PlayerScreen extends StatelessWidget {
  const PlayerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<PlayerProvider>(context);
    final song = provider.currentSong;

    if (song == null) {
      return Scaffold(
        backgroundColor: UiColors.bg,
        appBar: AppBar(),
        body: const Center(
          child: Text('Không có bài nào đang phát',
              style: TextStyle(color: UiColors.textFaint)),
        ),
      );
    }

    final total = provider.playlist.length;
    final index = provider.currentIndex >= 0 ? provider.currentIndex : 0;

    return Scaffold(
      backgroundColor: UiColors.bg,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.chevronDown,
              size: 22, color: UiColors.text),
          onPressed: () => Navigator.pop(context),
        ),
        // Tape-counter style track position: TR 03 / 12
        title: Text(
          'TR ${(index + 1).toString().padLeft(2, '0')} / ${total.toString().padLeft(2, '0')}',
          style: const TextStyle(
            fontSize: 11,
            fontFamily: 'monospace',
            letterSpacing: 2,
            color: UiColors.textFaint,
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(
              _modeIcon(provider.playMode),
              size: 20,
              color: provider.playMode == PlayMode.sequential
                  ? UiColors.textDim
                  : UiColors.accent,
            ),
            onPressed: () => provider.cyclePlayMode(),
            tooltip: _modeTooltip(provider.playMode),
          ),
          if (song.lyrics.trim().isNotEmpty)
            IconButton(
              icon: const Icon(Icons.lyrics_outlined,
                  size: 20, color: UiColors.textDim),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) =>
                        LyricsScreen(song: song, provider: provider)),
              ),
              tooltip: 'Lời bài hát nhúng trong file',
            ),
          IconButton(
            icon: Icon(
              Icons.graphic_eq,
              size: 20,
              color:
                  provider.showSpectrum ? UiColors.accent : UiColors.textFaint,
            ),
            onPressed: () => provider.toggleSpectrum(),
            tooltip: provider.showSpectrum ? 'Tắt phổ âm' : 'Bật phổ âm',
          ),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(0.5),
          child: Divider(height: 0.5, thickness: 0.5, color: UiColors.line),
        ),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          _ArtworkBackdrop(path: song.coverPath),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Column(
                children: [
                  if (provider.errorMessage != null)
                    _ErrorBanner(provider: provider),

                  // Vinyl deck: fills the whole area. The disc is drawn
                  // larger than the deck on purpose — it overflows and is
                  // clipped, only the spinning centre label must stay fully
                  // visible. The negative horizontal margin cancels the
                  // column's 24px padding so the record bleeds to the screen
                  // edges instead of being cut short inside them.
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: 8, horizontal: -24),
                      child: _VinylDeck(
                        song: song,
                        provider: provider,
                        isPlaying: provider.isPlaying,
                      ),
                    ),
                  ),

                  // Spectrum (toggled from the app bar).
                  if (provider.showSpectrum)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: const BoxDecoration(
                        color: UiColors.surface,
                        border: Border(
                          top: BorderSide(color: UiColors.line, width: 0.5),
                          bottom: BorderSide(color: UiColors.line, width: 0.5),
                        ),
                      ),
                      child: SpectrumVisualizer(
                          isPlaying: provider.isPlaying, height: 72),
                    ),

                  // Codec spec line: "FLAC · 96kHz / 24bit   HI-RES"
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '${song.formatString}  ·  ${song.specsLabel}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                          letterSpacing: 1,
                          color: UiColors.textFaint,
                        ),
                      ),
                      if (song.isHiRes) ...[
                        const SizedBox(width: 10),
                        const Text(
                          'HI-RES',
                          style: TextStyle(
                            fontSize: 10,
                            letterSpacing: 1.5,
                            fontWeight: FontWeight.w700,
                            color: UiColors.accent,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),

                  // DSD conversion progress (first play of a .dsf file).
                  if (provider.isConvertingDsd)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: UiColors.accent),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Chuyển DSD → PCM · ${(provider.dsdProgress * 100).round()}%',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontFamily: 'monospace',
                              color: UiColors.textFaint,
                            ),
                          ),
                        ],
                      ),
                    ),

                  if (song.lyrics.trim().isNotEmpty) ...[
                    _LyricPreview(song: song, provider: provider),
                    const SizedBox(height: 12),
                  ],

                  Text(
                    song.title,
                    style: const TextStyle(
                      color: UiColors.text,
                      fontSize: 19,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    song.artist,
                    style:
                        const TextStyle(color: UiColors.textDim, fontSize: 13),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 20),

                  // Seekbar + elapsed/total. It listens to the position notifier
                  // directly so playback ticks never rebuild the library screens.
                  _SeekBar(provider: provider),
                  const SizedBox(height: 10),

                  // Transport controls: prev | -10s | play | +10s | next
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton(
                        icon: const Icon(LucideIcons.skipBack,
                            color: UiColors.text, size: 28),
                        onPressed: () => provider.playPrevious(),
                        tooltip: 'Bài trước',
                      ),
                      IconButton(
                        icon: const Icon(Icons.replay_10,
                            color: UiColors.textDim, size: 26),
                        onPressed: () => provider.seekBy(-10),
                        tooltip: 'Tua lại 10 giây',
                      ),
                      // Play button: quiet circle outline, no gradient / glow.
                      Container(
                        width: 62,
                        height: 62,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: UiColors.line, width: 1.5),
                          color: UiColors.surface,
                        ),
                        child: IconButton(
                          iconSize: 30,
                          padding: EdgeInsets.zero,
                          icon: provider.isConvertingDsd
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: UiColors.accent),
                                )
                              : Icon(
                                  provider.isPlaying
                                      ? LucideIcons.pause
                                      : LucideIcons.play,
                                  color: UiColors.text,
                                ),
                          onPressed: () => provider.togglePlayPause(),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.forward_10,
                            color: UiColors.textDim, size: 26),
                        onPressed: () => provider.seekBy(10),
                        tooltip: 'Tua tới 10 giây',
                      ),
                      IconButton(
                        icon: const Icon(LucideIcons.skipForward,
                            color: UiColors.text, size: 28),
                        onPressed: () => provider.playNext(),
                        tooltip: 'Bài sau',
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Blurred, darkened cover art as the player backdrop; falls back to a soft
/// colour gradient sampled from the artwork when no cover is available.
class _ArtworkBackdrop extends StatefulWidget {
  const _ArtworkBackdrop({required this.path});

  final String path;

  @override
  State<_ArtworkBackdrop> createState() => _ArtworkBackdropState();
}

class _ArtworkBackdropState extends State<_ArtworkBackdrop> {
  List<Color> _colors = const [];
  String _loadedPath = '';
  Uint8List? _imageBytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _ArtworkBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) _load();
  }

  Future<void> _load() async {
    final path = widget.path;
    if (path.isEmpty) {
      if (_colors.isNotEmpty ||
          _loadedPath.isNotEmpty ||
          _imageBytes != null) {
        setState(() {
          _colors = const [];
          _loadedPath = '';
          _imageBytes = null;
        });
      }
      return;
    }
    final bytes = await readFileBytes(path);
    if (bytes == null || bytes.isEmpty) {
      if (mounted) setState(() => _colors = const []);
      return;
    }
    try {
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 24);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData();
      codec.dispose();
      frame.image.dispose();
      if (data == null) return;
      final colors =
          sampleArtworkColors(data.buffer.asUint8List(), data.lengthInBytes);
      if (mounted && path == widget.path) {
        setState(() {
          _colors = colors;
          _loadedPath = path;
          _imageBytes = bytes;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _colors = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = _colors;
    final hasColors = colors.length >= 3 && _loadedPath == widget.path;
    final image = _imageBytes;
    final hasImage =
        image != null && image.isNotEmpty && _loadedPath == widget.path;
    if (hasImage) {
      return Stack(
        fit: StackFit.expand,
        children: [
          // Low-res decode, heavy blur and a dark scrim keep the record,
          // lyrics and transport readable over the artwork.
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 42, sigmaY: 42),
            child: Image.memory(
              image,
              fit: BoxFit.cover,
              cacheWidth: 160,
              gaplessPlayback: true,
              filterQuality: FilterQuality.low,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x99000000), Color(0xCC000000)],
              ),
            ),
          ),
        ],
      );
    }
    return AnimatedContainer(
      duration: const Duration(milliseconds: 450),
      decoration: BoxDecoration(
        color: UiColors.bg,
        gradient: hasColors
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(UiColors.bg, colors[0], 0.55)!,
                  Color.lerp(UiColors.bg, colors[1], 0.35)!,
                  Color.lerp(UiColors.bg, colors[2], 0.45)!,
                ],
              )
            : null,
      ),
    );
  }
}

/// Picks three representative, muted tones from raw RGBA artwork pixels.
List<Color> sampleArtworkColors(Uint8List rgba, int length) {
  if (rgba.length < 4) return const [];
  final pixels = length < rgba.length ? length : rgba.length;
  final count = pixels ~/ 4;
  if (count == 0) return const [];
  final buckets = <int, List<int>>{};
  final step = count > 900 ? count ~/ 900 : 1;
  for (var i = 0; i < count; i += step) {
    final o = i * 4;
    if (o + 3 >= rgba.length) break;
    final r = rgba[o];
    final g = rgba[o + 1];
    final b = rgba[o + 2];
    final key = ((r >> 5) << 6) | ((g >> 5) << 3) | (b >> 5);
    final bucket = buckets.putIfAbsent(key, () => [0, 0, 0, 0]);
    bucket[0] += r;
    bucket[1] += g;
    bucket[2] += b;
    bucket[3]++;
  }
  if (buckets.isEmpty) return const [];
  final ranked = buckets.values
      .map((b) => (
            r: b[0] / b[3],
            g: b[1] / b[3],
            b: b[2] / b[3],
            weight: b[3],
            luma: (0.299 * b[0] + 0.587 * b[1] + 0.114 * b[2]) / b[3],
          ))
      .toList()
    ..sort((a, b) => b.weight.compareTo(a.weight));
  final picked = <({double r, double g, double b, int weight, double luma})>[];
  for (final c in ranked) {
    // Skip near-black and near-white buckets: they make a muddy or glaring
    // backdrop rather than a recognizable tint of the cover.
    if (c.luma < 24 || c.luma > 225) continue;
    if (picked.any((p) =>
        (p.r - c.r).abs() + (p.g - c.g).abs() + (p.b - c.b).abs() < 90)) {
      continue;
    }
    picked.add(c);
    if (picked.length == 3) break;
  }
  final fallback = ranked.isNotEmpty
      ? ranked.first
      : (r: 20.0, g: 20.0, b: 20.0, weight: 1, luma: 20.0);
  while (picked.length < 3) {
    picked.add(fallback);
  }
  return [
    for (final c in picked)
      Color.fromARGB(
        255,
        (c.r * 1.15).clamp(0, 255).round(),
        (c.g * 1.15).clamp(0, 255).round(),
        (c.b * 1.15).clamp(0, 255).round(),
      ),
  ];
}

/// One-line lyric preview on the player: the current synced line when the
/// embedded lyrics carry timestamps, otherwise the first plain-text line.
/// Tapping opens the full lyrics sheet.
class _LyricPreview extends StatelessWidget {
  const _LyricPreview({required this.song, required this.provider});

  final Song song;
  final PlayerProvider provider;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: provider.positionNotifier,
      builder: (context, position, _) {
        final line = currentLyricLine(song, position);
        if (line == null || line.isEmpty) return const SizedBox.shrink();
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => LyricsScreen(song: song, provider: provider)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(
              line,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: UiColors.text,
                fontSize: 14,
                fontWeight: FontWeight.w500,
                height: 1.35,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Returns the active line of [song] at [position]. Synced lyrics use the last
/// cue at or before the position; plain lyrics return their first non-empty
/// line so the track still shows something without pretending to sync.
String? currentLyricLine(Song song, Duration position) {
  final cues = song.lyricCues;
  if (cues.isNotEmpty) {
    String? line;
    for (final cue in cues) {
      if (cue.timestamp <= position) {
        line = cue.text;
      } else {
        break;
      }
    }
    if (line != null) return line;
    return cues.first.text;
  }
  final raw = song.lyrics.trim();
  if (raw.isEmpty) return null;
  for (final line in raw.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    if (RegExp(r'^\[(?:ar|ti|al|by|offset|re|ve):.*\]$', caseSensitive: false)
        .hasMatch(trimmed)) {
      continue;
    }
    return trimmed;
  }
  return null;
}

/// Full-screen lyrics from the file's embedded tag. Timed lyrics highlight and
/// auto-scroll; unsynced lyrics are shown as plain text.
class LyricsScreen extends StatelessWidget {
  const LyricsScreen({super.key, required this.song, required this.provider});

  final Song song;
  final PlayerProvider provider;

  @override
  Widget build(BuildContext context) {
    final synced = song.lyricCues.isNotEmpty;
    return Scaffold(
      backgroundColor: UiColors.bg,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.chevronDown,
              size: 22, color: UiColors.text),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          synced ? 'LỜI BÀI HÁT · ĐỒNG BỘ' : 'LỜI BÀI HÁT',
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 2,
            color: UiColors.textFaint,
          ),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(0.5),
          child: Divider(height: 0.5, thickness: 0.5, color: UiColors.line),
        ),
      ),
      body: synced
          ? _SyncedLyrics(song: song, provider: provider)
          : _PlainLyrics(song: song),
    );
  }
}

class _PlainLyrics extends StatelessWidget {
  const _PlainLyrics({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context) {
    final lines = song.lyrics
        .split('\n')
        .where((l) => !RegExp(r'^\s*\[(?:ar|ti|al|by|offset|re|ve):',
                caseSensitive: false)
            .hasMatch(l))
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 40),
      children: [
        Text(
          song.title,
          style: const TextStyle(
              color: UiColors.text, fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(song.artist,
            style: const TextStyle(color: UiColors.textDim, fontSize: 12.5)),
        const SizedBox(height: 10),
        const Text(
          'Lời bài hát lấy từ tag nhúng trong file (không có timestamp nên không đồng bộ).',
          style: TextStyle(
              color: UiColors.textFaint, fontSize: 10.5, height: 1.45),
        ),
        const SizedBox(height: 20),
        for (final line in lines)
          if (line.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text(
                line.trim(),
                style: const TextStyle(
                    color: UiColors.textDim, fontSize: 15, height: 1.5),
              ),
            ),
      ],
    );
  }
}

class _SyncedLyrics extends StatefulWidget {
  const _SyncedLyrics({required this.song, required this.provider});

  final Song song;
  final PlayerProvider provider;

  @override
  State<_SyncedLyrics> createState() => _SyncedLyricsState();
}

class _SyncedLyricsState extends State<_SyncedLyrics> {
  final ScrollController _scroll = ScrollController();
  int _active = -1;

  @override
  void initState() {
    super.initState();
    widget.provider.positionNotifier.addListener(_onTick);
    _onTick();
  }

  @override
  void didUpdateWidget(covariant _SyncedLyrics oldWidget) {
    super.didUpdateWidget(oldWidget);
    oldWidget.provider.positionNotifier.removeListener(_onTick);
    widget.provider.positionNotifier.addListener(_onTick);
  }

  @override
  void dispose() {
    widget.provider.positionNotifier.removeListener(_onTick);
    _scroll.dispose();
    super.dispose();
  }

  void _onTick() {
    final cues = widget.song.lyricCues;
    final position = widget.provider.positionNotifier.value;
    var active = -1;
    for (var i = 0; i < cues.length; i++) {
      if (cues[i].timestamp <= position) {
        active = i;
      } else {
        break;
      }
    }
    if (active != _active) {
      setState(() => _active = active);
      if (active >= 0 && _scroll.hasClients) {
        final target =
            (active * 46.0 - 180).clamp(0.0, _scroll.position.maxScrollExtent);
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cues = widget.song.lyricCues;
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(24, 160, 24, 160),
      itemCount: cues.length,
      itemBuilder: (context, i) {
        final active = i == _active;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 180),
            style: TextStyle(
              color: active ? UiColors.accent : UiColors.textFaint,
              fontSize: active ? 18 : 15,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              height: 1.35,
            ),
            child: Text(cues[i].text, textAlign: TextAlign.center),
          ),
        );
      },
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.provider});

  final PlayerProvider provider;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: const BoxDecoration(
        color: UiColors.surface,
        border: Border(bottom: BorderSide(color: UiColors.line, width: 0.5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, color: UiColors.accent, size: 16),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              provider.errorMessage!,
              style: const TextStyle(color: UiColors.textDim, fontSize: 12),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, color: UiColors.textFaint, size: 15),
            onPressed: provider.clearError,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
  }
}

/// Vinyl platter with an animated record and a draggable tonearm. Dragging the
/// stylus radially from the outside edge toward the centre seeks through the
/// track; the seek is committed once when the drag ends.
class _VinylDeck extends StatefulWidget {
  const _VinylDeck({
    required this.song,
    required this.provider,
    required this.isPlaying,
  });

  final Song song;
  final PlayerProvider provider;
  final bool isPlaying;

  @override
  State<_VinylDeck> createState() => _VinylDeckState();
}

class _VinylDeckState extends State<_VinylDeck>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin;
  double? _dragProgress;
  bool _draggingArm = false;
  double _dragStartPointerAngle = 0;
  double _dragStartProgress = 0;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    _syncSpin();
  }

  @override
  void didUpdateWidget(covariant _VinylDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) _syncSpin();
  }

  void _syncSpin() {
    if (widget.isPlaying) {
      _spin.repeat();
    } else {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  double _progressFromPosition(Duration position) {
    final total = widget.provider.duration.inMilliseconds;
    if (total <= 0) return 0;
    return (position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  Duration _positionForProgress(double progress) {
    final total = widget.provider.duration.inMilliseconds;
    return Duration(milliseconds: (total * progress).round());
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final deck = _DeckGeometry(size);
        return ValueListenableBuilder<Duration>(
          valueListenable: widget.provider.positionNotifier,
          builder: (context, position, _) {
            final progress = _dragProgress ?? _progressFromPosition(position);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (details) {
                final point = details.localPosition;
                final pivot = deck.pivot;
                final tip = deck.tip(progress);
                final distanceFromPivot = (point - pivot).distance;
                final armDistance = _distanceToSegment(point, pivot, tip);
                // Ignore the counterweight end (behind the pivot, where the
                // angle is unstable), and let the rest of the arm be grabbed.
                final onArm = distanceFromPivot > deck.armLength * .16 &&
                    distanceFromPivot < deck.armLength * 1.06 &&
                    armDistance <= size.shortestSide * .10;
                if (onArm) {
                  setState(() {
                    _draggingArm = true;
                    _dragProgress = progress;
                    _dragStartProgress = progress;
                    _dragStartPointerAngle = _pointerAngle(point, deck);
                  });
                }
              },
              onPanUpdate: (details) {
                if (!_draggingArm) return;
                final angle = _pointerAngle(details.localPosition, deck);
                final delta = math.atan2(
                    math.sin(angle - _dragStartPointerAngle),
                    math.cos(angle - _dragStartPointerAngle));
                final next = (_dragStartProgress +
                        delta / (deck.alphaOuter - deck.alphaInner))
                    .clamp(0.0, 1.0);
                setState(() => _dragProgress = next);
              },
              onPanEnd: (_) async {
                if (!_draggingArm) return;
                final targetProgress = _dragProgress ?? progress;
                setState(() {
                  _draggingArm = false;
                  _dragProgress = null;
                });
                if (widget.provider.duration > Duration.zero) {
                  await widget.provider
                      .seek(_positionForProgress(targetProgress));
                }
              },
              onPanCancel: () => setState(() {
                _draggingArm = false;
                _dragProgress = null;
              }),
              child: ClipRect(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // The disc is bigger than the deck: position it from the
                    // deck centre and let ClipRect trim the overflow.
                    Positioned(
                      left: (size.width - deck.discSize) / 2,
                      top: (size.height - deck.discSize) / 2,
                      child: SizedBox(
                        width: deck.discSize,
                        height: deck.discSize,
                        child: AnimatedBuilder(
                          animation: _spin,
                          builder: (context, child) => Transform.rotate(
                            angle: _spin.value * 6.283185307179586,
                            child: child,
                          ),
                          child: _VinylRecord(song: widget.song),
                        ),
                      ),
                    ),
                    CustomPaint(
                      painter:
                          _TonearmPainter(deck: deck, progress: progress),
                      child: const SizedBox.expand(),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

double _distanceToSegment(Offset point, Offset start, Offset end) {
  final vector = end - start;
  final lengthSquared = vector.dx * vector.dx + vector.dy * vector.dy;
  final t = (((point - start).dx * vector.dx + (point - start).dy * vector.dy) /
          lengthSquared)
      .clamp(0.0, 1.0);
  final closest = start + vector * t;
  return (point - closest).distance;
}

/// Geometry of the vinyl deck, derived from the deck's layout size.
///
/// The disc is intentionally drawn at 1.5x the deck's shortest side: it
/// overflows the deck and is clipped (only one corner of the record needs to
/// be on screen), while the spinning centre label stays fully visible. The
/// tonearm sweep angles are solved from the pivot/disc geometry so the stylus
/// still travels from the outer groove (progress 0) to just outside the label
/// (progress 1) whatever the deck size or aspect ratio.
class _DeckGeometry {
  _DeckGeometry(Size size) : size = size {
    final disc = math.max(size.shortestSide, 1.0) * 1.5;
    final c = size.center(Offset.zero);
    final p = Offset(size.width * .88, size.height * .12);
    final toCentre = c - p;
    final dist = math.max(toCentre.distance, 1.0);
    final base = math.atan2(toCentre.dy, toCentre.dx);
    final rad = disc / 2;
    final labelR = disc * .20;
    final armLen = dist + labelR * 1.15;
    double sweep(double r) {
      final cosAlpha = (armLen * armLen + dist * dist - r * r) /
          (2 * armLen * dist);
      return math.acos(cosAlpha.clamp(-1.0, 1.0));
    }

    discSize = disc;
    center = c;
    pivot = p;
    distance = dist;
    baseAngle = base;
    radius = rad;
    labelRadius = labelR;
    armLength = armLen;
    alphaOuter = sweep(rad * .92);
    alphaInner = sweep(labelR * 1.15);
  }

  final Size size;
  late final double discSize;
  late final Offset center;
  late final Offset pivot;
  late final double distance;
  late final double baseAngle;
  late final double radius;
  late final double labelRadius;
  late final double armLength;
  late final double alphaOuter;
  late final double alphaInner;

  /// Stylus tip for progress 0..1: outer groove → just outside the label.
  Offset tip(double progress) {
    final alpha = alphaOuter + (alphaInner - alphaOuter) * progress;
    final angle = baseAngle - alpha;
    return pivot + Offset(math.cos(angle), math.sin(angle)) * armLength;
  }
}

/// Angle of [point] around the tonearm pivot. Because the arm sweeps around
/// that pivot, dragging the pointer along an arc moves progress one-to-one.
double _pointerAngle(Offset point, _DeckGeometry deck) =>
    math.atan2(point.dy - deck.pivot.dy, point.dx - deck.pivot.dx);

class _VinylRecord extends StatelessWidget {
  const _VinylRecord({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context) {
    final cover = song.coverPath.isNotEmpty
        ? localCoverImage(song.coverPath, fit: BoxFit.cover, cacheWidth: 640)
        : null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.maxWidth;
        return Stack(
          alignment: Alignment.center,
          children: [
            // Platter fills the whole box; the deck clips the overflow.
            Container(
              width: side,
              height: side,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(
                  colors: [
                    Color(0xFF303033),
                    Color(0xFF09090B),
                    Color(0xFF171719)
                  ],
                  stops: [0, .68, 1],
                ),
                border: Border.all(color: const Color(0x665C5C60)),
                boxShadow: const [
                  BoxShadow(
                      color: Color(0x77000000),
                      blurRadius: 25,
                      offset: Offset(0, 12)),
                ],
              ),
              child: CustomPaint(painter: _RecordGroovesPainter()),
            ),
            // Centre label: enlarged artwork reaching the label edge — no
            // gold ring (the rim visible behind the cover was reported as an
            // artifact). Only a faint dark hairline defines the label.
            Container(
              width: side * .40,
              height: side * .40,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: UiColors.surface,
                border: Border.all(color: const Color(0x59000000), width: 1),
              ),
              child: cover ??
                  const Center(
                    child: Icon(LucideIcons.music,
                        color: UiColors.textFaint, size: 48),
                  ),
            ),
            Container(
              width: side * .016,
              height: side * .016,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFD7D4CC),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RecordGroovesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7;
    for (var i = 0; i < 25; i++) {
      final r = radius * (.43 + i * .021);
      groove.color =
          i.isEven ? const Color(0x365D5D60) : const Color(0x1CFFFFFF);
      canvas.drawCircle(center, r, groove);
    }
    final shine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0x33FFFFFF);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius * .82),
      -2.4,
      .65,
      false,
      shine,
    );
  }

  @override
  bool shouldRepaint(covariant _RecordGroovesPainter oldDelegate) => false;
}

class _TonearmPainter extends CustomPainter {
  const _TonearmPainter({required this.deck, required this.progress});

  final _DeckGeometry deck;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final pivot = deck.pivot;
    final tip = deck.tip(progress);
    final armVector = tip - pivot;
    // All widths scale with the arm length so the tonearm grows with the deck.
    final w = deck.armLength;
    final counterweight = pivot - armVector * .12;
    canvas.drawLine(
      counterweight,
      tip,
      Paint()
        ..color = const Color(0xFFD6D1C8)
        ..strokeWidth = w * .020
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      counterweight,
      w * .045,
      Paint()..color = const Color(0xFF77716A),
    );
    canvas.drawCircle(
      pivot,
      w * .060,
      Paint()..color = const Color(0xFFB7864D),
    );
    canvas.drawCircle(
      pivot,
      w * .024,
      Paint()..color = const Color(0xFFE6D3B5),
    );
    final head = tip - armVector * .06;
    canvas.drawLine(
      tip,
      head,
      Paint()
        ..color = const Color(0xFFE8E1D6)
        ..strokeWidth = w * .028
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      tip,
      w * .032,
      Paint()..color = const Color(0xFFB7864D),
    );
  }

  @override
  bool shouldRepaint(covariant _TonearmPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.deck != deck;
}

String _formatDuration(Duration duration) {
  String twoDigits(int n) => n.toString().padLeft(2, '0');
  final minutes = twoDigits(duration.inMinutes.remainder(60));
  final seconds = twoDigits(duration.inSeconds.remainder(60));
  return '$minutes:$seconds';
}

/// Thin seek bar that only rebuilds itself on position ticks. While dragging,
/// the thumb follows the finger and the seek is sent once on release, so the
/// native player is not flooded with seek calls.
class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.provider});

  final PlayerProvider provider;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _dragMs;

  @override
  Widget build(BuildContext context) {
    final provider = widget.provider;
    return ValueListenableBuilder<Duration>(
      valueListenable: provider.positionNotifier,
      builder: (context, position, _) {
        final duration = provider.duration;
        final totalMs = duration.inMilliseconds.toDouble();
        final shown = _dragMs ?? position.inMilliseconds.toDouble();
        final value = shown.clamp(0.0, totalMs > 0 ? totalMs : 1.0);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SliderTheme(
              data: const SliderThemeData(
                trackHeight: 2,
                thumbShape: RoundSliderThumbShape(enabledThumbRadius: 3.5),
                overlayShape: RoundSliderOverlayShape(overlayRadius: 12),
                activeTrackColor: UiColors.accent,
                inactiveTrackColor: UiColors.line,
                thumbColor: UiColors.text,
                overlayColor: Color(0x22D8A657),
              ),
              child: Slider(
                value: value,
                max: totalMs > 0 ? totalMs : 1.0,
                onChanged:
                    totalMs > 0 ? (val) => setState(() => _dragMs = val) : null,
                onChangeEnd: totalMs > 0
                    ? (val) {
                        setState(() => _dragMs = null);
                        provider.seek(Duration(milliseconds: val.toInt()));
                      }
                    : null,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _formatDuration(_dragMs != null
                        ? Duration(milliseconds: _dragMs!.toInt())
                        : position),
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontFamily: 'monospace',
                      color: UiColors.textFaint,
                    ),
                  ),
                  Text(
                    _formatDuration(duration),
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontFamily: 'monospace',
                      color: UiColors.textFaint,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
