part of 'renderer.dart';

/// Reuse the two short transients at their absolute output frames. No wall
/// clock, note attacks or independent rounding of beat lengths are involved.
final class _Metronome {
  _Metronome(CantusRenderer renderer)
    : _strong = _click(renderer.sampleRate, 1600, .54),
      _weak = _click(renderer.sampleRate, 1100, .36) {
    final control = renderer.controller;
    // The next free-time boundary follows the performed route, even on
    // a jump. A click can cross several very short metered bars first.
    final pauses = control.timeline.visits
        .where((v) => control.score.measures[v.measure].freeTime)
        .iterator;
    var hasPause = pauses.moveNext();
    for (final beat in control.timeline.beats) {
      while (hasPause && pauses.current.start <= beat.start) {
        hasPause = pauses.moveNext();
      }
      final frame = renderer.frameAt(beat.start);
      final stop = hasPause
          ? renderer.frameAt(pauses.current.start)
          : renderer.frameCount;
      _beats.add((
        frame: frame,
        end: math.min(frame + _strong.length, stop),
        downbeat: beat.downbeat,
      ));
    }
  }

  final Float32List _strong, _weak;
  final _beats = <({int frame, int end, bool downbeat})>[];

  static Float32List _click(int rate, double hz, double level) {
    final samples = Float32List((rate * .035).round());
    for (var i = 0; i < samples.length; i++) {
      final t = i / rate;
      final phase = 2 * math.pi * hz * t;
      final envelope = math.min(1.0, t * 2000) * math.exp(-175 * t);
      samples[i] =
          level * envelope * (math.sin(phase) + .22 * math.sin(2.1 * phase));
    }
    return samples;
  }

  void mix(Float32List stereo, int start, double gain) {
    final end = start + stereo.length ~/ 2;
    // Include a click already in progress at a seek or block boundary.
    var lo = 0, hi = _beats.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_beats[mid].end <= start) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    for (var i = lo; i < _beats.length; i++) {
      final beat = _beats[i];
      if (beat.frame >= end) break;
      final click = beat.downbeat ? _strong : _weak;
      final from = math.max(start, beat.frame);
      final to = math.min(end, beat.end);
      for (var frame = from; frame < to; frame++) {
        final value = gain * click[frame - beat.frame];
        final left = (frame - start) * 2;
        stereo[left] += value;
        stereo[left + 1] += value;
      }
    }
  }
}
