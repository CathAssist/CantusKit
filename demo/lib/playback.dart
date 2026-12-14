import 'dart:async';

import 'package:cantus_core/cantus_core.dart';
import 'package:flutter/foundation.dart';

import 'native_track.dart' if (dart.library.js_interop) 'web_track.dart';
import 'preview_track.dart';
import 'score.dart';
import 'synth.dart';

typedef LocalUrl = ({Uri uri, Future<void> Function() revoke});
typedef MakeUrl = FutureOr<LocalUrl> Function(Uint8List bytes, String mime);

/// Equal-length WAVs for the voices and a separate metronome. Every transport
/// command applies to all players, even when their gain is zero.
class Playback extends ChangeNotifier {
  Playback(
    this.control,
    this.route,
    this.sound,
    this.makeUrl, {
    this.createTrack = LocalTrack.new,
  }) {
    position.addListener(_selection);
    _selection();
  }

  final CantusController control;
  final RouteSpec route;
  final Sound sound;
  final MakeUrl makeUrl;
  final PreviewTrack Function() createTrack;
  final position = ValueNotifier(Duration.zero);
  // The notation watches position directly. The inspector needs an update
  // only on a change of measure or active notes, including rests and gaps.
  final current = ValueNotifier<(MeasureVisit?, List<Occurrence>)>((
    null,
    const [],
  ));

  void _selection() {
    final at = position.value;
    final visit = timeline.visitAt(at);
    final events = timeline.activeAt(at);
    if (current.value.$1 != visit || !listEquals(current.value.$2, events)) {
      current.value = (visit, events);
    }
  }

  // The null key is the practice click. It never joins the score's voices.
  final _tracks = <Voice?, PreviewTrack>{};
  final _urls = <Future<LocalUrl>>[];
  final _subscriptions = <StreamSubscription>[];
  Timeline get timeline => control.timeline;
  Duration get duration => timeline.duration;
  bool _disposed = false;
  Future<void>? _closing;
  Future<void>? _closingMetronome;
  bool ready = false;
  bool playing = false;
  bool waiting = false;
  bool playBlocked = false;
  String? error;
  String? metronomeError;
  int _seekId = 0;
  int _startId = 0;

  Future<void> prepare({bool resume = false}) async {
    waiting = resume;
    try {
      final voices = control.score.voices;
      // Keep the user's mix editable while the renderer solos each track.
      final isolated = route.build(control.score);
      final renderer = sound.renderer(isolated);
      if (voices.isEmpty || renderer.frameCount == 0) {
        throw UnsupportedError('当前路线没有可播放的音符。');
      }
      final trackBytes = renderer.frameCount * 4;
      if (trackBytes * voices.length > maxWaveBytes) {
        throw UnsupportedError('分轨音频超过 128 MiB，请缩短演唱路线。');
      }

      Future<void> renderTrack(Voice? voice) async {
        final wave = await waveBytes(
          renderer,
          () => _disposed || error != null,
        );
        if (_disposed || wave == null) return;
        // Own the file even if the window closes while it is being written.
        final pending = Future<LocalUrl>.sync(() => makeUrl(wave, 'audio/wav'));
        _urls.add(pending);
        final url = await pending;
        if (_disposed || error != null) return;
        final track = _tracks[voice] = createTrack();
        await track.load(url.uri);
        if (_disposed || error != null) return;
        _subscriptions.add(track.errors.listen((e) => _trackFailed(voice, e)));
      }

      for (final v in voices) {
        if (_disposed || error != null) return;
        isolated.setSolo(v, true);
        await renderTrack(v);
        isolated.setSolo(v, false);
        isolated.setMuted(v, true);
      }
      if (_disposed || error != null) return;
      // All voices are now muted on the isolated controller. Keep the first
      // voice as clock and preserve playback if only the click won't fit.
      if (trackBytes * (voices.length + 1) > maxWaveBytes) {
        metronomeError = '加入节拍器会超过 128 MiB，请缩短演唱路线。';
      } else {
        try {
          renderer.metronomeGain = 1;
          await renderTrack(null);
        } catch (e) {
          _trackFailed(null, e);
        }
      }
      if (_disposed || error != null) return;
      final clock = _tracks.values.first;
      _subscriptions.add(
        clock.positions.listen((at) {
          if (!playing || _disposed) return;
          position.value = at > duration ? duration : at;
        }),
      );
      _subscriptions.add(
        clock.ended.listen((_) {
          if (!_disposed && playing) {
            pause();
            position.value = duration;
          }
        }),
      );
      ready = true;
      syncMix();
      setSpeed(sound.speed);
      notifyListeners();
      if (waiting) {
        await _start();
      } else {
        await seek(position.value);
      }
    } catch (e) {
      _fail(e);
    }
  }

  // The click follows transport even when muted. A failure of this optional
  // player must never take the score or its position clock down with it.
  void _trackFailed(Voice? voice, Object cause) {
    if (voice != null) {
      _fail(cause);
      return;
    }
    if (_disposed || error != null || metronomeError != null) return;
    metronomeError = '节拍器暂不可用，其他声部仍可播放。';
    debugPrint('CantusKit metronome: $cause');
    final track = _tracks.remove(null);
    if (track != null) _closingMetronome = _cleanUp(track.dispose);
    if (ready) notifyListeners();
  }

  Future<void> _forTracks(
    Future<void> Function(Voice?, PreviewTrack) action,
  ) async {
    await Future.wait([
      for (final entry in _tracks.entries)
        Future<void>.sync(() => action(entry.key, entry.value))
            .catchError((Object e) => _trackFailed(entry.key, e)),
    ]);
  }

  void _fail(Object e) {
    if (_disposed || error != null) return;
    error = e is UnsupportedError ? e.message : '音频输出失败 · $e';
    ready = false;
    pause();
    _closing ??= _release();
  }

  void syncMix() {
    if (!ready) return;
    final click = sound.metronome ? sound.metronomeVolume : 0.0;
    unawaited(
      _forTracks((voice, track) {
        final gain = voice == null ? click : control.gain(voice);
        return track.setVolume(sound.volume * gain);
      }),
    );
  }

  void setSpeed(double speed) {
    sound.speed = speed;
    unawaited(_forTracks((_, track) => track.setSpeed(speed)));
  }

  Future<void> seek(Duration target) async {
    position.value = target;
    if (!ready) return;
    final id = ++_seekId;
    await _forTracks((_, track) => track.seek(target));
    if (!_disposed && id == _seekId && !playing) position.value = target;
  }

  void pause() {
    playing = false;
    waiting = false;
    unawaited(
      _forTracks((_, track) async {
        if (track.playing) await track.pause();
      }),
    );
    notifyListeners();
  }

  Future<void> toggle() async {
    if (_disposed || error != null) return;
    if (playing || waiting) {
      pause();
      return;
    }
    playBlocked = false;
    waiting = true;
    notifyListeners();
    if (ready) await _start();
  }

  Future<void> _start() async {
    final id = ++_startId;
    // Re-align the tracks on every resume, including replay from the end.
    await seek(position.value >= duration ? Duration.zero : position.value);
    if (_disposed || !ready || !waiting || id != _startId) return;
    waiting = false;
    playing = true;
    // Desktop play() may complete only at pause/end. Start all tracks together.
    unawaited(
      _forTracks((voice, track) async {
        try {
          await track.play();
        } on PlaybackBlocked {
          if (_disposed || !playing || id != _startId) return;
          // A denial specific to the optional click must not stop the voices.
          if (voice == null) rethrow;
          playBlocked = true;
          pause();
        }
      }),
    );
    notifyListeners();
  }

  Future<void> _cleanUp(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      // One failed plugin operation must not strand the other tracks.
      debugPrint('CantusKit audio cleanup: $e');
    }
  }

  Future<void> _release() async {
    // Windows can hold the WAV open until just_audio finishes disposing.
    await Future.wait(_subscriptions.map((sub) => _cleanUp(sub.cancel)));
    await Future.wait(_tracks.values.map((track) => _cleanUp(track.dispose)));
    await _closingMetronome;
    await Future.wait(
      _urls.map((url) => _cleanUp(() async => (await url).revoke())),
    );
    _tracks.clear();
    _urls.clear();
    _subscriptions.clear();
  }

  Future<void> close() {
    _disposed = true;
    return _closing ??= _release();
  }

  @override
  void dispose() {
    close();
    current.dispose();
    position.dispose();
    super.dispose();
  }
}
