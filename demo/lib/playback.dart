import 'dart:async';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_playback.dart';
import 'package:flutter/foundation.dart';

import 'native_output.dart' if (dart.library.js_interop) 'web_output.dart';
import 'preview_output.dart';
import 'synth.dart';

class Playback extends ChangeNotifier {
  Playback(this.control, this.sound, {PreviewOutput? output})
    : _output = output ?? LocalOutput() {
    position.addListener(_selection);
    _selection();
  }

  final CantusController control;
  final Sound sound;
  final PreviewOutput _output;
  final position = ValueNotifier(Duration.zero);
  final current = ValueNotifier<(MeasureVisit?, List<Occurrence>)>((
    null,
    const [],
  ));
  Timeline get timeline => control.timeline;
  Duration get duration => timeline.duration;
  CantusPlayer? _player;
  StreamSubscription<Duration>? _positions;
  Future<void>? _closing;
  int _request = 0;
  bool get ready => _player != null && error == null && _closing == null;
  bool playing = false;
  bool waiting = false;
  bool playBlocked = false;
  String? error;
  String? metronomeError;

  void _selection() {
    final at = position.value;
    final visit = timeline.visitAt(at);
    final events = timeline.activeAt(at);
    if (current.value.$1 != visit || !listEquals(current.value.$2, events)) {
      current.value = (visit, events);
    }
  }

  // Compile the schedule without opening an audio device or rendering PCM.
  void prepare() {
    if (_closing != null || ready) return;
    try {
      final renderer = sound.renderer(control);
      if (control.score.voices.isEmpty || renderer.frameCount == 0) {
        throw UnsupportedError('当前路线没有可播放的音符。');
      }
      final player = _player = CantusPlayer(renderer, output: _output.factory);
      if (position.value != Duration.zero) player.seek(position.value);
      _positions = player.positions.listen((at) {
        if (!playing || _closing != null) return;
        position.value = at;
        if (player.state == PlaybackState.completed) {
          position.value = duration;
          _idle();
          notifyListeners();
        }
      }, onError: _fail);
      syncMix();
      notifyListeners();
      if (waiting) unawaited(_start());
    } catch (e) {
      _fail(e);
    }
  }

  void _fail(Object cause) {
    if (_closing != null) return;
    error = cause is UnsupportedError ? cause.message : '音频输出失败 · $cause';
    unawaited(close());
    notifyListeners();
  }

  void syncMix() {
    if (!ready) return;
    _player!.configure(masterGain: sound.volume);
    if (metronomeError != null) return;
    try {
      _player!.configure(
        metronomeGain: sound.metronome ? sound.metronomeVolume : 0,
      );
    } on UnsupportedError catch (e) {
      metronomeError = '节拍器暂不可用，其他声部仍可播放。';
      debugPrint('CantusKit metronome: $e');
      notifyListeners();
    }
  }

  void configure() {
    if (!ready) return;
    try {
      _player!.configure(
        speed: sound.speed,
        transpose: sound.transpose,
        programs: sound.programs,
        ambience: sound.ambience,
      );
    } catch (e) {
      _fail(e);
    }
  }

  void setSpeed(double speed) {
    sound.speed = speed;
    configure();
  }

  bool _resumeAfterDrag = false;

  // Keep the score responsive while scrubbing, without opening a device
  // and filling a new queue on every pointer move.
  void beginDrag() {
    _resumeAfterDrag = playing || waiting;
    if (_resumeAfterDrag) pause();
  }

  void endDrag() {
    if (_resumeAfterDrag && position.value < duration && !playing && !waiting) {
      unawaited(toggle());
    }
    _resumeAfterDrag = false;
  }

  void seek(Duration target) {
    if (_closing != null) return;
    try {
      _player?.seek(target);
      position.value = target;
      if (target == duration) pause();
    } catch (e) {
      _fail(e);
    }
  }

  // A paused or completed score has no active queue. Release the browser's
  // audio hardware too, but keep the session available for the next gesture.
  void _idle() {
    playing = waiting = false;
    unawaited(
      _output.suspend().catchError((Object e) {
        debugPrint('CantusKit audio suspension: $e');
      }),
    );
  }

  void pause() {
    if (_closing != null) return;
    _request++;
    final cancelling = waiting;
    try {
      final player = _player;
      if (player != null) {
        if (cancelling) {
          // Invalidate a pending native device open as well as the UI request.
          player.seek(position.value);
        } else {
          player.pause();
          position.value = player.position;
        }
      }
      _idle();
      notifyListeners();
    } catch (e) {
      _fail(e);
    }
  }

  Future<void> toggle() async {
    if (_closing != null) return;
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
    final request = ++_request;
    try {
      await _output.activate();
      if (_request != request) return;
      final player = _player!;
      await player.prepare();
      if (_request != request) return;
      player.play();
      position.value = player.position;
      playing = player.state == PlaybackState.playing;
    } on PlaybackBlocked {
      if (_request != request) return;
      playBlocked = true;
    } catch (e) {
      if (_request == request) _fail(e);
      return;
    }
    waiting = false;
    if (!playing) _idle();
    notifyListeners();
  }

  Future<void> close() {
    _request++;
    playing = waiting = false;
    return _closing ??= _release();
  }

  Future<void> _release() async {
    final cancel = _positions?.cancel();
    _player?.dispose();
    await cancel;
    await _output.close();
  }

  @override
  void dispose() {
    unawaited(close());
    current.dispose();
    position.dispose();
    super.dispose();
  }
}
