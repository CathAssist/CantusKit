import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'preview_track.dart';

class LocalTrack implements PreviewTrack {
  LocalTrack({web.HTMLAudioElement? audio})
    : _audio = audio ?? web.HTMLAudioElement();

  final web.HTMLAudioElement _audio;
  final _loaded = Completer<void>();
  Timer? _poll;
  int _request = 0;
  bool _disposed = false;

  @override
  Future<void> load(Uri uri) async {
    final ready = _audio.onCanPlay.listen((_) {
      if (!_loaded.isCompleted) _loaded.complete();
    });
    final failed = errors.listen((error) {
      if (!_loaded.isCompleted) _loaded.completeError(error);
    });
    try {
      _audio.preload = 'auto';
      _audio.src = uri.toString();
      await _loaded.future;
    } finally {
      await ready.cancel();
      await failed.cancel();
    }
  }

  @override
  Stream<Object> get errors =>
      _audio.onError.map((_) => StateError(_audio.error?.message ?? '无法播放音轨'));
  @override
  Stream<void> get ended => _audio.onEnded;

  // The timer only requests a refresh. HTML media time can stay still during
  // startup and buffering, and already accounts for changes in playback rate.
  late final _positions = StreamController<Duration>.broadcast(
    sync: true,
    onCancel: () => _poll?.cancel(),
  );
  @override
  Stream<Duration> get positions => _positions.stream.distinct();

  @override
  bool get playing => !_audio.paused;

  @override
  Future<void> play() async {
    final id = ++_request;
    try {
      await _audio.play().toDart;
    } catch (error) {
      // Pausing or unloading can reject an outstanding play promise.
      if (id != _request) return;
      if ((error as JSAny).isA<web.DOMException>() &&
          (error as web.DOMException).name == 'NotAllowedError') {
        throw const PlaybackBlocked();
      }
      rethrow;
    }
    if (id != _request || !_positions.hasListener) return;
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(milliseconds: 20), (_) {
      if (_audio.ended) {
        _poll?.cancel();
      } else if (!_audio.seeking && !_audio.paused) {
        _positions.add(
          Duration(microseconds: (_audio.currentTime * 1e6).round()),
        );
      }
    });
  }

  @override
  Future<void> pause() async {
    _request++;
    _poll?.cancel();
    _audio.pause();
  }

  @override
  Future<void> seek(Duration at) async {
    final seconds = at.inMicroseconds / 1e6;
    if (_audio.currentTime != seconds) _audio.currentTime = seconds;
  }

  @override
  Future<void> setVolume(double gain) async => _audio.volume = gain;

  @override
  Future<void> setSpeed(double rate) async => _audio.playbackRate = rate;

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    if (!_loaded.isCompleted) _loaded.complete();
    await pause();
    _audio.removeAttribute('src');
    _audio.load();
    await _positions.close();
  }
}
