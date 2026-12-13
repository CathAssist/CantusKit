import 'dart:async';

import 'package:cantus_core/cantus_core.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'score.dart';
import 'synth.dart';

typedef LocalUrl = ({Uri uri, Future<void> Function() revoke});
typedef MakeUrl = FutureOr<LocalUrl> Function(Uint8List bytes, String mime);

/// One pre-rendered WAV per voice, including leading/trailing silence. Every
/// transport command applies to all players, even when their gain is zero.
class Playback extends ChangeNotifier {
  Playback(this.control, this.route, this.sound, this.makeUrl) {
    position.addListener(_selection);
    _selection();
  }

  final CantusController control;
  final RouteSpec route;
  final Sound sound;
  final MakeUrl makeUrl;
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

  final _tracks = <Voice, AudioPlayer>{};
  final _urls = <Future<LocalUrl>>[];
  final _subscriptions = <StreamSubscription>[];
  Timeline get timeline => control.timeline;
  Duration get duration => timeline.duration;
  bool _disposed = false;
  Future<void>? _closing;
  bool ready = false;
  bool playing = false;
  bool waiting = false;
  String? error;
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
      if (renderer.frameCount * 4 * voices.length > maxWaveBytes) {
        throw UnsupportedError('分轨音频超过 128 MiB，请缩短演唱路线。');
      }
      for (final v in voices) {
        if (_disposed || error != null) return;
        isolated.setSolo(v, true);
        final wave = await waveBytes(
          renderer,
          () => _disposed || error != null,
        );
        if (_disposed || wave == null) return;
        isolated.setSolo(v, false);
        // Own the file even if the window closes while it is being written.
        final pending = Future<LocalUrl>.sync(() => makeUrl(wave, 'audio/wav'));
        _urls.add(pending);
        final url = await pending;
        if (_disposed || error != null) return;
        final track = _tracks[v] = AudioPlayer();
        _subscriptions.add(track.errorStream.listen(_fail));
        await track.setAudioSource(AudioSource.uri(url.uri));
      }
      if (_disposed || error != null) return;
      final clock = _tracks.values.first;
      _subscriptions.add(
        clock
            .createPositionStream(
              minPeriod: const Duration(milliseconds: 25),
              maxPeriod: const Duration(milliseconds: 25),
            )
            .listen((at) {
              if (!playing || _disposed) return;
              position.value = at > duration ? duration : at;
            }),
      );
      _subscriptions.add(
        clock.processingStateStream.listen((state) {
          if (!_disposed && playing && state == ProcessingState.completed) {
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

  void _fail(Object e) {
    if (_disposed || error != null) return;
    error = e is UnsupportedError ? e.message : '音频输出失败 · $e';
    ready = false;
    pause();
    _closing ??= _release();
  }

  void syncMix() {
    if (!ready) return;
    for (final entry in _tracks.entries) {
      entry.value
          .setVolume(sound.volume * control.gain(entry.key))
          .catchError(_fail);
    }
  }

  void setSpeed(double speed) {
    sound.speed = speed;
    for (final track in _tracks.values) {
      track.setSpeed(speed).catchError(_fail);
    }
  }

  Future<void> seek(Duration target) async {
    position.value = target;
    if (!ready) return;
    final id = ++_seekId;
    try {
      await Future.wait(_tracks.values.map((p) => p.seek(target)));
      if (!_disposed && id == _seekId && !playing) position.value = target;
    } catch (e) {
      _fail(e);
    }
  }

  void pause() {
    playing = false;
    waiting = false;
    for (final track in _tracks.values) {
      if (track.playing) track.pause().catchError(_fail);
    }
    notifyListeners();
  }

  Future<void> toggle() async {
    if (_disposed || error != null) return;
    if (playing || waiting) {
      pause();
      return;
    }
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
    for (final track in _tracks.values) {
      // play() completes at pause/end. Start all tracks in the same turn.
      track.play().catchError(_fail);
    }
    notifyListeners();
  }

  Future<void> _release() async {
    Future<void> release(Future<void> Function() action) async {
      try {
        await action();
      } catch (e) {
        // One failed plugin operation must not strand the other tracks.
        debugPrint('CantusKit audio cleanup: $e');
      }
    }

    // Windows can hold the WAV open until just_audio finishes disposing.
    await Future.wait(_subscriptions.map((sub) => release(sub.cancel)));
    await Future.wait(_tracks.values.map((track) => release(track.dispose)));
    await Future.wait(
      _urls.map((url) => release(() async => (await url).revoke())),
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
