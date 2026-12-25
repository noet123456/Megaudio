import 'dart:async';

import 'package:just_audio/just_audio.dart';

import '../models/song.dart';
import 'audio_handler.dart';

class AudioPlayerService {
  /// On Android the audio_service handler owns the active player. Elsewhere a
  /// plain AudioPlayer is used.
  final MegaudioAudioHandler? _handler;
  AudioPlayer? _plain;
  AudioPlayer? _transitionPlayer;
  bool _isCustomDspEnabled = true;
  int? _preferredOutputDeviceId;
  int _transitionToken = 0;
  final List<StreamSubscription<dynamic>> _backendSubscriptions = [];
  final StreamController<PlayerState> _playerStates =
      StreamController<PlayerState>.broadcast();
  final StreamController<Duration> _positions =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _durations =
      StreamController<Duration?>.broadcast();
  final StreamController<ProcessingState> _processingStates =
      StreamController<ProcessingState>.broadcast();

  AudioPlayerService({MegaudioAudioHandler? handler}) : _handler = handler {
    final h = _handler;
    if (h != null) {
      h.onSkipNext = () async => onMediaSkipNext?.call();
      h.onSkipPrevious = () async => onMediaSkipPrevious?.call();
    }
    _attachBackendStreams();
  }

  Future<void> Function()? onMediaSkipNext;
  Future<void> Function()? onMediaSkipPrevious;

  Song? currentSong;
  Future<void> _loadQueue = Future.value();

  AudioPlayer get _player => _handler?.player ?? (_plain ??= AudioPlayer());
  AudioPlayer get player => _player;
  bool get isCustomDspEnabled => _isCustomDspEnabled;

  set customDspEnabled(bool value) => _isCustomDspEnabled = value;

  Stream<PlayerState> get playerStateStream => _playerStates.stream;
  Stream<Duration> get positionStream => _positions.stream;
  Stream<Duration?> get durationStream => _durations.stream;
  Stream<ProcessingState> get processingStateStream => _processingStates.stream;

  void _attachBackendStreams() {
    for (final subscription in _backendSubscriptions) {
      unawaited(subscription.cancel());
    }
    _backendSubscriptions
      ..clear()
      ..add(
          _player.playerStateStream.listen(_playerStates.add, onError: (_) {}))
      ..add(_player.positionStream.listen(_positions.add, onError: (_) {}))
      ..add(_player.durationStream.listen(_durations.add, onError: (_) {}))
      ..add(_player.processingStateStream
          .listen(_processingStates.add, onError: (_) {}));
  }

  Future<bool> loadSong(Song song, {String? playPath}) {
    _cancelTransition();
    final task = _loadQueue.then((_) => _doLoad(song, playPath));
    _loadQueue = task.then<void>((_) {}, onError: (_) {});
    return task;
  }

  Future<bool> _doLoad(Song song, String? playPath) async {
    await _cancelTransition();
    currentSong = song;
    final path = playPath ?? song.path;
    if (path.isEmpty) return false;
    try {
      final h = _handler;
      if (h != null) {
        await h.loadSong(song, playPath: path);
        return true;
      }
      await _player.setFilePath(path);
      unawaited(_player.setLoopMode(LoopMode.off).catchError((Object _) {}));
      unawaited(_player.play().catchError((Object _) {}));
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Starts a short two-player overlap and promotes the incoming player when
  /// the fade finishes. Returns false if the source cannot be prepared.
  Future<bool> crossfadeTo(
    Song song, {
    String? playPath,
    required Duration duration,
  }) async {
    if (duration <= Duration.zero) return false;
    final token = ++_transitionToken;
    final outgoing = _player;
    AudioPlayer? incoming;
    try {
      incoming = AudioPlayer();
      _transitionPlayer = incoming;
      if (_preferredOutputDeviceId != null) {
        // Best-effort routing on the incoming stream; some backends (e.g.
        // Windows MediaPlayer) may not support it, so never fail the fade.
        try {
          await incoming.setPreferredOutputDevice(_preferredOutputDeviceId);
        } catch (_) {}
      }
      await incoming.setVolume(0);
      await incoming.setFilePath(playPath ?? song.path);
      if (token != _transitionToken) {
        await incoming.dispose();
        return false;
      }
      unawaited(incoming.play().catchError((Object _) {}));
      final stopwatch = Stopwatch()..start();
      while (stopwatch.elapsed < duration && token == _transitionToken) {
        final progress =
            (stopwatch.elapsed.inMicroseconds / duration.inMicroseconds)
                .clamp(0.0, 1.0);
        await Future.wait([
          outgoing.setVolume(1 - progress),
          incoming.setVolume(progress),
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      if (token != _transitionToken) return false;
      await outgoing.setVolume(0);
      final incomingPosition = incoming.position;
      final oldPlayer = outgoing;
      // Detach before promoting: a concurrent loadSong() must not mistake the
      // promoted player for a disposable transition and dispose it.
      _transitionPlayer = null;
      final h = _handler;
      if (h != null) {
        await h.replacePlayer(incoming, song);
        _attachBackendStreams();
      } else {
        _plain = incoming;
        _attachBackendStreams();
        await oldPlayer.dispose();
      }
      if (token != _transitionToken) {
        // A manual load superseded the fade while the player was promoted.
        // Leave the already-promoted player to that load.
        return false;
      }
      currentSong = song;
      await incoming.setLoopMode(LoopMode.off);
      await incoming.setVolume(1);
      final durationTotal = incoming.duration ?? song.duration;
      if (durationTotal > Duration.zero && incomingPosition < durationTotal) {
        await incoming.seek(incomingPosition);
      }
      return true;
    } catch (_) {
      if (token == _transitionToken) {
        try {
          await outgoing.setVolume(1);
        } catch (_) {}
        if (incoming != null) {
          try {
            await incoming.dispose();
          } catch (_) {}
        }
        _transitionPlayer = null;
      }
      return false;
    }
  }

  Future<void> _cancelTransition() async {
    _transitionToken++;
    final player = _transitionPlayer;
    _transitionPlayer = null;
    if (player != null) {
      try {
        await player.dispose();
      } catch (_) {}
    }
    try {
      await _player.setVolume(1);
    } catch (_) {}
  }

  Future<void> play() async {
    try {
      final h = _handler;
      if (h != null) {
        await h.play();
      } else {
        unawaited(_player.play().catchError((Object _) {}));
      }
      final transition = _transitionPlayer;
      if (transition != null && !transition.playing) {
        unawaited(transition.play().catchError((Object _) {}));
      }
    } catch (_) {}
  }

  Future<void> pause() async {
    try {
      await _player.pause();
      final transition = _transitionPlayer;
      if (transition != null) await transition.pause();
    } catch (_) {}
  }

  Future<void> seek(Duration position) async {
    try {
      await _player.seek(position);
      final transition = _transitionPlayer;
      if (transition != null) await transition.seek(Duration.zero);
    } catch (_) {}
  }

  Future<bool> setPreferredOutputDevice(int? deviceId) async {
    _preferredOutputDeviceId = deviceId;
    try {
      final p = _handler?.player ?? _plain;
      if (p == null) return false;
      return await p.setPreferredOutputDevice(deviceId);
    } catch (_) {
      return false;
    }
  }

  void cancelPendingCrossfade() {
    final player = _transitionPlayer;
    _transitionToken++;
    _transitionPlayer = null;
    if (player != null) {
      unawaited(player.dispose());
      unawaited(_player.setVolume(1).catchError((Object _) {}));
    }
  }

  Future<void> setRepeatOne(bool on) async {
    try {
      await _player.setLoopMode(on ? LoopMode.one : LoopMode.off);
    } catch (_) {}
  }

  Future<void> seekBy(int seconds) async {
    try {
      final dur = _player.duration ?? Duration.zero;
      var target = _player.position + Duration(seconds: seconds);
      if (target < Duration.zero) target = Duration.zero;
      if (dur > Duration.zero && target > dur) target = dur;
      await _player.seek(target);
    } catch (_) {}
  }

  void toggleCustomDsp() {
    _isCustomDspEnabled = !_isCustomDspEnabled;
  }

  void dispose() {
    unawaited(_cancelTransition());
    for (final subscription in _backendSubscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_playerStates.close());
    unawaited(_positions.close());
    unawaited(_durations.close());
    unawaited(_processingStates.close());
    _plain?.dispose();
  }
}
