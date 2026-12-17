import 'dart:async';
import 'dart:math' as math;

import 'package:cantus_core/cantus_core.dart';
import 'device_stub.dart' if (dart.library.io) 'device.dart';
import 'output.dart';
import 'renderer.dart';

enum PlaybackState { stopped, playing, paused, completed, disposed }

/// Drives a short PCM queue. Timer wakes only refill the queue and publish
/// positions. Only consumed frames advance the playhead, including during
/// rests. Positions exposed to the host are always in the original score.
final class CantusPlayer {
  CantusPlayer(CantusRenderer renderer, {AudioOutputFactory? output})
    : _renderer = renderer,
      _output = output;

  CantusRenderer _renderer;
  final AudioOutputFactory? _output;
  AudioOutput? _ready;
  int _revision = 0;
  final _positions = StreamController<Duration>.broadcast();
  final _states = StreamController<PlaybackState>.broadcast();
  AudioOutput? _device;
  Timer? _timer;
  PlaybackState _state = PlaybackState.stopped;
  Duration _cursor = Duration.zero;
  int _origin = 0, _underruns = 0;
  late PcmReader _reader;
  // Android can request multiple bursts before the producer runs again.
  // A single burst can exceed 100 ms (4810 frames at 48 kHz). Keeping
  // additional PCM ready does not advance the device clock.
  late final int _capacity =
      _renderer.sampleRate * bufferMillis(_output != null) ~/ 1000;

  CantusController get controller => _renderer.controller;
  Duration get duration => controller.timeline.duration;
  Map<Voice, int> get programs => _renderer.programs;
  double get speed => _renderer.speed;
  double get metronomeGain => _renderer.metronomeGain;
  int get transpose => _renderer.transpose;
  PlaybackState get state => _state;
  Stream<PlaybackState> get states => _states.stream;

  /// A clock suitable for a Flutter ValueNotifier. Asynchronous device
  /// failures are delivered here as errors, leaving the player paused.
  Stream<Duration> get positions => _positions.stream;
  int get underruns => _underruns + (_device?.underruns ?? 0);

  Duration get position {
    final device = _device;
    if (device == null) return _cursor;
    // Until the first sample is consumed, preserve the exact lyric anchor.
    // A round trip via integral frames can put the cursor just before it.
    final played = device.playedFrames;
    return played == 0 ? _cursor : _renderer.positionAt(_origin + played);
  }

  PerformanceSnapshot get snapshot => controller.at(position);

  void _check() {
    if (_state == PlaybackState.disposed) {
      throw StateError('Player is disposed');
    }
  }

  void _publish(PlaybackState state) {
    if (state != _state) {
      _state = state;
      _states.add(state);
    }
    _positions.add(_cursor);
  }

  /// Optionally prepare the output while loading a score. Opening a cold
  /// system audio device can be expensive, so do that off the UI isolate.
  /// A simultaneous seek, stop, play, or disposal invalidates the result.
  Future<void> prepare() async {
    _check();
    if (_device != null || _ready != null) return;
    final start = _cursor == duration ? 0 : _renderer.frameAt(_cursor);
    final length = _renderer.frameCount - start;
    if (length <= 0) return;
    final revision = ++_revision;
    final rate = _renderer.sampleRate;
    final factory = _output;
    final device = factory == null
        ? await prepareDevice(rate, _capacity, length)
        : factory(rate, _capacity, length);
    if (revision != _revision) {
      device.close();
    } else {
      _ready = device;
    }
  }

  /// Start or resume. Play after completion starts a new performance.
  void play() {
    _check();
    if (_device != null) return;
    if (_cursor >= duration) _cursor = Duration.zero;
    _origin = _renderer.frameAt(_cursor);
    final remaining = _renderer.frameCount - _origin;
    if (remaining <= 0) {
      _cursor = duration;
      _publish(PlaybackState.completed);
      return;
    }
    try {
      _revision++;
      _device =
          _ready ??
          (_output ?? openDevice)(_renderer.sampleRate, _capacity, remaining);
      _ready = null;
      _reader = _renderer.open(startFrame: _origin);
      _fill(0);
      _device!.start();
      _timer = Timer.periodic(const Duration(milliseconds: 15), _pump);
      _publish(PlaybackState.playing);
    } catch (_) {
      _release();
      _publish(PlaybackState.paused);
      rethrow;
    }
  }

  void _fill(int played) {
    final count = math.min(
      _capacity + played - (_reader.frame - _origin),
      _renderer.frameCount - _reader.frame,
    );
    if (count <= 0) return;
    _device!.write(_reader.read(count));
  }

  void _pump(Timer timer) {
    if (timer != _timer) return;
    try {
      final played = _device!.playedFrames;
      if (played > 0) _cursor = _renderer.positionAt(_origin + played);
      if (_cursor >= duration) {
        _release();
        _publish(PlaybackState.completed);
      } else {
        _fill(played);
        _positions.add(_cursor);
      }
    } catch (error, trace) {
      _release();
      _publish(PlaybackState.paused);
      _positions.addError(error, trace);
    }
  }

  void _release() {
    _revision++;
    _ready?.close();
    _ready = null;
    _timer?.cancel();
    _timer = null;
    final device = _device;
    _device = null;
    if (device != null) {
      _underruns += device.underruns;
      device.close();
    }
  }

  void pause() {
    _check();
    if (_device == null) return;
    try {
      _cursor = position;
    } finally {
      _release();
      _publish(
        _cursor == duration ? PlaybackState.completed : PlaybackState.paused,
      );
    }
  }

  void seek(Duration target) {
    _check();
    if (target < Duration.zero || target > duration) {
      throw ArgumentError.value(target, 'target', 'Outside performance');
    }
    final running = _device != null;
    _release();
    _cursor = target;
    if (target == duration) {
      _publish(PlaybackState.completed);
    } else if (running) {
      play();
    } else {
      _publish(PlaybackState.paused);
    }
  }

  /// Re-schedule around the consumed position. Compile and validate first,
  /// so a rejected setting cannot interrupt a playing score.
  /// [programs] replaces all per-voice overrides. Pass an empty map to
  /// restore the score, or omit it to keep the current selection.
  /// [masterGain] and [metronomeGain] take effect on the next block without
  /// reopening the device. A change of [ambience] starts a fresh room tail.
  void configure({
    double? speed,
    double? ambience,
    double? masterGain,
    int? transpose,
    Map<Voice, int>? programs,
    double? metronomeGain,
  }) {
    _check();
    if ((speed == null || speed == this.speed) &&
        (ambience == null || ambience == _renderer.ambience) &&
        (transpose == null || transpose == this.transpose) &&
        (programs == null ||
            (programs.length == this.programs.length &&
                programs.entries.every(
                  (e) => this.programs[e.key] == e.value,
                )))) {
      if (masterGain != null && !(masterGain >= 0 && masterGain <= 1)) {
        throw ArgumentError.value(masterGain, 'masterGain');
      }
      if (metronomeGain != null) _renderer.metronomeGain = metronomeGain;
      if (masterGain != null) _renderer.masterGain = masterGain;
      return;
    }
    final next = _renderer.withSettings(
      speed: speed,
      ambience: ambience,
      masterGain: masterGain,
      transpose: transpose,
      programs: programs,
      metronomeGain: metronomeGain,
    );
    final running = _device != null;
    _cursor = position;
    _release();
    _renderer = next;
    if (running && _cursor < duration) {
      play();
    } else if (running) {
      _publish(PlaybackState.completed);
    }
  }

  void stop() {
    _check();
    _release();
    _cursor = Duration.zero;
    _publish(PlaybackState.stopped);
  }

  void dispose() {
    if (_state == PlaybackState.disposed) return;
    _release();
    _state = PlaybackState.disposed;
    _states.add(_state);
    _states.close();
    _positions.close();
  }
}
