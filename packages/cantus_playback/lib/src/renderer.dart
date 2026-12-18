import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cantus_core/cantus_core.dart';

import 'instruments.dart';

part 'metronome.dart';

/// A sounding attack scheduled on the device grid. End is the key release,
/// exclusive of the short acoustic decay. Program numbers are one-based.
final class PlaybackNote {
  final SoundingNote source;
  final int startFrame, endFrame, program, velocity;
  final double midi, hz, _left, _right;
  final PlaybackInstrument _instrument;

  Voice get voice => source.attack.note.voice;

  PlaybackNote._(
    this.source,
    this.startFrame,
    this.endFrame,
    this.midi,
    this.program,
    this.velocity,
    double volume,
    double pan,
    this._instrument,
  ) : hz = 440 * math.pow(2, (midi - 69) / 12).toDouble(),
      _left = volume * math.cos((pan + 1) * math.pi / 4),
      _right = volume * math.sin((pan + 1) * math.pi / 4);
}

/// Compile once per performance, speed or transposition. A change in
/// controller gain/solo/mute is picked up on the next render call.
final class CantusRenderer {
  final CantusController controller;
  final int sampleRate;
  final double speed;
  final int transpose;
  final InstrumentBank bank;
  final Map<Voice, int> programs;
  final int defaultVelocity;
  late double _masterGain;

  /// Shared by open readers. Affects the next block, including clicks.
  double get masterGain => _masterGain;
  set masterGain(double value) {
    if (!value.isFinite || value < 0 || value > 1) {
      throw ArgumentError.value(value, 'masterGain');
    }
    _masterGain = value;
  }

  final double ambience;
  _Metronome? _metronome;
  double _metronomeGain = 0;
  late final List<PlaybackNote> notes;
  late final int frameCount;
  late final int _release = (sampleRate * .34).round();
  late final _tail = _releaseCurve(_release);
  // Choir Aahs release is 919 timecents after preset adjustments.
  late final _choirTail = _choirRelease(sampleRate);

  // Only used during synchronous stereo synthesis. Even a whole-score read
  // needs at most 64 KiB of temporary choir PCM, shared across notes.
  late final _choirLeft = Float64List(4096);
  late final _choirRight = Float64List(_choirLeft.length);
  final _latest = <int>[];
  final _tones = _ToneCache();
  bool _centered = true;
  final _boundaries = <int, Duration>{};

  CantusRenderer(
    this.controller, {
    this.sampleRate = 48000,
    this.speed = 1,
    this.transpose = 0,
    this.defaultVelocity = 72,
    double masterGain = 1,
    this.ambience = .16,
    double metronomeGain = 0,
    InstrumentBank? bank,
    Map<Voice, int> programs = const {},
  }) : bank = bank ?? InstrumentBank(),
       programs = Map.unmodifiable(programs) {
    RangeError.checkValueInInterval(sampleRate, 8000, 192000, 'sampleRate');
    RangeError.checkValueInInterval(defaultVelocity, 1, 127, 'defaultVelocity');
    this.masterGain = masterGain;
    if (!ambience.isFinite || ambience < 0 || ambience > 1) {
      throw ArgumentError.value(ambience, 'ambience');
    }
    if (!speed.isFinite || speed < .25 || speed > 4) {
      throw ArgumentError.value(speed, 'speed', 'Expected 0.25 to 4');
    }
    for (final entry in programs.entries) {
      if (!controller.score.lyricLines.containsKey(entry.key)) {
        throw ArgumentError.value(entry.key, 'programs', 'Unknown voice');
      }
      RangeError.checkValueInInterval(entry.value, 1, 128, 'program');
    }
    final timeline = controller.timeline;
    frameCount = frameAt(timeline.duration);
    this.metronomeGain = metronomeGain;
    // Rounding a frame back to microseconds can land just before a lyric
    // change. Include rests, written tie continuations and empty measures.
    // When several changes share a frame, the last one takes effect.
    void remember(Duration time) {
      final frame = frameAt(time);
      final previous = _boundaries[frame];
      if (previous == null || time > previous) _boundaries[frame] = time;
    }

    for (final visit in timeline.visits) {
      remember(visit.start);
    }
    for (final event in timeline.events) {
      remember(event.start);
      remember(event.end);
    }
    notes = List.unmodifiable(_schedule());
  }

  /// Live click volume in [0, 1], independent of voice mute and solo.
  /// Zero disables the metronome. New readers and open readers share the mix.
  double get metronomeGain => _metronomeGain;
  set metronomeGain(double value) {
    if (!value.isFinite || value < 0 || value > 1) {
      throw ArgumentError.value(value, 'metronomeGain', 'Expected 0 to 1');
    }
    if (value > 0) _metronome ??= _Metronome(this);
    _metronomeGain = value;
  }

  /// Map absolute positions, never a sum of individually rounded durations.
  int frameAt(Duration position) =>
      (position.inMicroseconds * (sampleRate / (1000000 * speed))).round();

  Duration positionAt(int frame) {
    if (frame >= frameCount) return controller.timeline.duration;
    return _boundaries[frame] ??
        Duration(
          microseconds: (frame * (1000000 * speed / sampleRate)).round(),
        );
  }

  CantusRenderer withSettings({
    double? speed,
    double? ambience,
    double? masterGain,
    int? transpose,
    Map<Voice, int>? programs,
    double? metronomeGain,
  }) => CantusRenderer(
    controller,
    sampleRate: sampleRate,
    bank: bank,
    programs: programs ?? this.programs,
    defaultVelocity: defaultVelocity,
    masterGain: masterGain ?? this.masterGain,
    ambience: ambience ?? this.ambience,
    metronomeGain: metronomeGain ?? this.metronomeGain,
    speed: speed ?? this.speed,
    transpose: transpose ?? this.transpose,
  );

  Iterable<PlaybackNote> get audibleNotes => notes.where(
    (n) =>
        masterGain > 0 &&
        n.velocity > 0 &&
        (n._left > 0 || n._right > 0) &&
        controller.gain(n.voice) > 0,
  );

  Iterable<PlaybackNote> _schedule() sync* {
    final score = controller.score;
    final levels = _dynamics(score);
    int longest = 0;
    for (final sound in controller.timeline.soundingNotes) {
      final note = sound.attack.note;
      final midi = sound.midi + transpose;
      if (!midi.isFinite || midi < 0 || midi > 127) {
        throw RangeError.value(midi, 'midi', 'Out of range for ${note.id}');
      }
      final part = score.parts[note.voice.part];
      final detail = score.notation[note.id];
      final id = detail?.instrumentIds.firstOrNull;
      final instrument = id == null
          ? part?.instruments.values.firstOrNull
          : part?.instruments[id];
      final program = programs[note.voice] ?? instrument?.program ?? 1;
      final volume = (instrument?.volume ?? 100) / 100;
      final pan = ((instrument?.pan ?? 0) / 90).clamp(-1.0, 1.0);
      final percent = detail?.dynamics ?? levels[note.id];
      var velocity = percent == null
          ? defaultVelocity
          : (percent * .9).clamp(0, 127).round();
      if (detail != null &&
          detail.marks.any((m) => m.kind == NoteMarkKind.accent)) {
        velocity = math.min(127, (velocity * 1.25).round());
      }
      final start = frameAt(sound.attack.start);
      final end = frameAt(sound.end);
      if (start >= end) continue;
      final patch = bank[program];
      if (pan != 0 || patch is SampledChoir) _centered = false;
      longest = math.max(longest, end + _envelope(patch).length);
      _latest.add(longest);
      yield PlaybackNote._(
        sound,
        start,
        end,
        midi,
        program,
        velocity,
        volume,
        pan,
        patch,
      );
    }
  }

  /// Start a new reader at an absolute output frame, with a fresh room tail.
  PcmReader open({int startFrame = 0}) {
    RangeError.checkValueInInterval(startFrame, 0, frameCount, 'startFrame');
    return PcmReader._(this, startFrame);
  }

  Float32List _render(int start, int count, _Room? room) {
    RangeError.checkValidRange(start, start + count, frameCount);
    final result = Float32List(count * 2);
    if (count == 0) return result;
    var lo = 0, hi = _latest.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_latest[mid] <= start) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }

    Float64List? scratch;
    for (var index = lo; index < notes.length; index++) {
      final n = notes[index];
      if (n.startFrame >= start + count) break;
      final from = math.max(start, n.startFrame);
      final to = math.min(
        start + count,
        n.endFrame + _envelope(n._instrument).length,
      );
      if (from >= to || n.velocity == 0) continue;
      final gain = controller.gain(n.voice) * n.velocity / 127 * .58;
      if (gain == 0) continue;
      final instrument = n._instrument;
      if (instrument is SampledChoir) {
        for (var at = from; at < to;) {
          final len = math.min(_choirLeft.length, to - at);
          instrument.renderStereo(
            Float64List.sublistView(_choirLeft, 0, len),
            Float64List.sublistView(_choirRight, 0, len),
            sampleRate,
            n.hz,
            at - n.startFrame,
          );
          _mix(result, _choirLeft, 0, n, gain, start, at, len, _choirRight);
          at += len;
        }
      } else if (instrument is BuiltInInstrument) {
        // Only the built-in oscillators are known to be pure. Gain, pan,
        // note duration and the room state are never part of a cached tone.
        for (var at = from; at < to;) {
          final offset = at - n.startFrame;
          final first = offset % _ToneCache.frames;
          final len = math.min(to - at, _ToneCache.frames - first);
          final samples = _tones.page(n, sampleRate, offset - first);
          _mix(result, samples, first, n, gain, start, at, len);
          at += len;
        }
      } else {
        final len = to - from;
        scratch ??= Float64List(count);
        scratch.fillRange(0, len, 0);
        instrument.render(
          Float64List.sublistView(scratch, 0, len),
          sampleRate,
          n.hz,
          from - n.startFrame,
          n.velocity,
        );
        _mix(result, scratch, 0, n, gain, start, from, len);
      }
    }
    if (_centered) {
      // With no panning, accumulate once into the first half of the
      // output. Expand backwards before applying the stereo reflections.
      for (var i = count - 1; i >= 0; i--) {
        result[i * 2 + 1] = result[i * 2] = result[i];
      }
    }
    room?.mix(result, ambience);
    // Keep clicks dry, centered and subject to the same master and limiter.
    if (_metronomeGain > 0) _metronome!.mix(result, start, _metronomeGain);
    // Preserve headroom when several voices meet in unison. Fade only
    // the last few milliseconds of scores that end on a sounding tone.
    final fade = sampleRate * .006;
    final edge = (frameCount - start - fade.ceil()).clamp(0, count);
    for (var i = 0; i < edge * 2; i++) {
      result[i] = _limit(result[i] * masterGain);
    }
    for (var i = edge; i < count; i++) {
      final gain = masterGain * ((frameCount - start - i - 1) / fade);
      result[2 * i] = _limit(result[2 * i] * gain);
      result[2 * i + 1] = _limit(result[2 * i + 1] * gain);
    }
    return result;
  }

  Float64List _envelope(PlaybackInstrument instrument) =>
      instrument is SampledChoir ? _choirTail : _tail;

  static Float64List _choirRelease(int rate) {
    final count = (rate * math.pow(2, 919 / 1200)).round();
    final tail = Float64List(count);
    // Exponential release to -100 dB. Do not shorten the sample loop.
    for (var i = 0; i < count; i++) {
      tail[i] = math.exp(-5 * math.ln10 * i / count);
    }
    return tail;
  }

  static Float64List _releaseCurve(int count) {
    final curve = Float64List(count);
    for (var i = 0; i < count; i++) {
      final t = 1 - i / count;
      curve[i] = t * t * t * t;
    }
    return curve;
  }

  void _mix(
    Float32List stereo,
    Float64List mono,
    int first,
    PlaybackNote n,
    double gain,
    int start,
    int from,
    int len, [
    Float64List? rightSamples,
  ]) {
    final tail = _envelope(n._instrument);
    final attack = sampleRate * .003;
    final offset = from - n.startFrame;
    final release = n.endFrame - from;
    final left = n._left, right = n._right;
    final step = _centered ? 1 : 2;
    var j = (from - start) * step;
    final end = math.min(release, len);
    var i = 0;
    // A short note may have overlapping attack and release.
    for (; i < len && i + offset < attack; i++, j += step) {
      var x = gain * ((i + offset) / attack);
      if (i >= release) x *= tail[i - release];
      stereo[j] += mono[first + i] * x * left;
      if (step == 2) {
        stereo[j + 1] += (rightSamples ?? mono)[first + i] * x * right;
      }
    }
    if (step == 1) {
      final level = gain * left;
      for (; i < end; i++, j++) {
        stereo[j] += mono[first + i] * level;
      }
      if (i == len) return;

      for (; i < len; i++, j++) {
        stereo[j] += mono[first + i] * level * tail[i - release];
      }
    } else {
      for (; i < len; i++, j += 2) {
        var x = gain;
        if (i >= release) x *= tail[i - release];
        stereo[j] += mono[first + i] * x * left;
        stereo[j + 1] += (rightSamples ?? mono)[first + i] * x * right;
      }
    }
  }
}

// Absolute offsets keep the oscillator phase independent of callback size
// and seek history. Bound the sample storage to 16 MiB per renderer.
final class _ToneCache {
  static const frames = 1024;
  static const capacity = (16 << 20) ~/ (frames * Float64List.bytesPerElement);
  final _pages = <(PlaybackInstrument, double, int, int), Float64List>{};
  final _order = Queue<(PlaybackInstrument, double, int, int)>();

  Float64List page(PlaybackNote n, int rate, int offset) {
    final key = (n._instrument, n.hz, n.velocity, offset);
    final hit = _pages[key];
    if (hit != null) return hit;
    final Float64List data;
    if (_pages.length == capacity) {
      data = _pages.remove(_order.removeFirst())!;
      data.fillRange(0, frames, 0);
    } else {
      data = Float64List(frames);
    }
    n._instrument.render(data, rate, n.hz, offset, n.velocity);
    _order.addLast(key);
    return _pages[key] = data;
  }
}

double _limit(double x) {
  if (x.abs() <= .75) return x;
  final over = x.abs() - .75;
  return x.sign * (.75 + .25 * over / (.25 + over));
}

// Resolve written dynamics before following the performance plan. A jump
// into the middle of a piece inherits the markings at that written location.
Map<String, double> _dynamics(Score score) {
  final active = <Voice, double>{};
  final result = <String, double>{};
  const marks = {
    'ppp': 24.0,
    'pp': 36.0,
    'p': 49.0,
    'mp': 64.0,
    'mf': 80.0,
    'f': 96.0,
    'ff': 112.0,
    'fff': 128.0,
  };
  for (final bar in score.measures) {
    final changes = bar.dynamics;
    var cursor = 0;
    void applyThrough(int tick) {
      while (cursor < changes.length && changes[cursor].tick <= tick) {
        final m = changes[cursor++];
        final level = m.percent ?? marks[m.symbol];
        if (level == null) continue;
        for (final v in score.voices) {
          if (m.part == v.part &&
              (m.staff == null || m.staff == v.staff) &&
              (m.voice == null || m.voice == v.voice)) {
            active[v] = level;
          }
        }
      }
    }

    for (final n in bar.notes) {
      applyThrough(n.start);
      final value = active[n.voice];
      if (value != null) result[n.id] = value;
    }
    applyThrough(bar.length);
  }
  return result;
}

/// Sequential stereo PCM. A reader owns only its playback cursor and the
/// room's delay lines. Live playback and WAVE export use this same path.
final class PcmReader {
  final CantusRenderer _renderer;
  final _Room? _room;
  int _frame;
  PcmReader._(this._renderer, this._frame)
    : _room = _renderer.ambience == 0 ? null : _Room(_renderer.sampleRate);

  int get frame => _frame;
  int get remaining => _renderer.frameCount - frame;

  Float32List read(int count) {
    final block = _renderer._render(frame, count, _room);
    _frame += count;
    return block;
  }
}

// Eight decorrelated reflections with damped, energy-preserving feedback.
// Keep the delay state across blocks, never across a discontinuous seek.
final class _Room {
  _Room(this.rate);
  final int rate;
  // A fresh reader cannot hear any reflection before the shortest delay.
  // Save its input only once and allocate the network if playback continues.
  Float64List? _initial;
  int _filled = 0;
  bool _started = false;
  late final _head = Int32List(8);
  late final _damped = Float64List(8);
  late final _lines = [
    for (final seconds in [
      .0179,
      .0217,
      .0262,
      .0293,
      .0331,
      .0377,
      .0413,
      .0439,
    ])
      Float64List((seconds * rate).round()),
  ];

  void mix(Float32List stereo, double amount) {
    if (!_started) {
      final frames = stereo.length ~/ 2;
      final delay = (.0179 * rate).round();
      if (_filled + frames <= delay) {
        final buffer = _initial ??= Float64List(delay);
        for (var i = 0; i < frames; i++) {
          buffer[_filled + i] = (stereo[2 * i] + stereo[2 * i + 1]) * .5;
        }
        _filled += frames;
        return;
      }
      if (_initial != null) {
        for (var k = 0; k < 8; k++) {
          _lines[k].setRange(0, _filled, _initial!);
          _head[k] = _filled == _lines[k].length ? 0 : _filled;
        }
        _initial = null;
      }
      _started = true;
    }
    // Run to the next wrap of any delay. The eight taps stay in registers
    // through the inner loop instead of indexing nested lists per sample.
    final wet = amount * .36;
    final head = _head, damped = _damped;
    final l0 = _lines[0];
    final l1 = _lines[1];
    final l2 = _lines[2];
    final l3 = _lines[3];
    final l4 = _lines[4];
    final l5 = _lines[5];
    final l6 = _lines[6];
    final l7 = _lines[7];
    var d0 = damped[0];
    var d1 = damped[1];
    var d2 = damped[2];
    var d3 = damped[3];
    var d4 = damped[4];
    var d5 = damped[5];
    var d6 = damped[6];
    var d7 = damped[7];
    for (int i = 0; i < stereo.length;) {
      var run = (stereo.length - i) ~/ 2;
      for (var k = 0; k < 8; k++) {
        run = math.min(run, _lines[k].length - head[k]);
      }
      final p0 = head[0];
      final p1 = head[1];
      final p2 = head[2];
      final p3 = head[3];
      final p4 = head[4];
      final p5 = head[5];
      final p6 = head[6];
      final p7 = head[7];
      for (var j = 0; j < run; j++, i += 2) {
        d0 += (l0[p0 + j] - d0) * .67;
        d1 += (l1[p1 + j] - d1) * .67;
        d2 += (l2[p2 + j] - d2) * .67;
        d3 += (l3[p3 + j] - d3) * .67;
        d4 += (l4[p4 + j] - d4) * .67;
        d5 += (l5[p5 + j] - d5) * .67;
        d6 += (l6[p6 + j] - d6) * .67;
        d7 += (l7[p7 + j] - d7) * .67;
        final sum = (d0 + d1 + d2 + d3 + d4 + d5 + d6 + d7) * .25;
        final input = (stereo[i] + stereo[i + 1]) * .5;
        l0[p0 + j] = input + .76 * (d0 - sum);
        l1[p1 + j] = input + .76 * (d1 - sum);
        l2[p2 + j] = input + .76 * (d2 - sum);
        l3[p3 + j] = input + .76 * (d3 - sum);
        l4[p4 + j] = input + .76 * (d4 - sum);
        l5[p5 + j] = input + .76 * (d5 - sum);
        l6[p6 + j] = input + .76 * (d6 - sum);
        l7[p7 + j] = input + .76 * (d7 - sum);
        stereo[i] += wet * (d0 + d2 - d4 + d6);
        stereo[i + 1] += wet * (d1 - d3 + d5 + d7);
      }
      for (var k = 0; k < 8; k++) {
        final next = head[k] + run;
        head[k] = next == _lines[k].length ? 0 : next;
      }
    }
    damped[0] = d0;
    damped[1] = d1;
    damped[2] = d2;
    damped[3] = d3;
    damped[4] = d4;
    damped[5] = d5;
    damped[6] = d6;
    damped[7] = d7;
  }
}
