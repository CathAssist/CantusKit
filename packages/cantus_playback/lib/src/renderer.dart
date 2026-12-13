import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cantus_core/cantus_core.dart';

import 'instruments.dart';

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
  final double masterGain;
  final double ambience;
  late final List<PlaybackNote> notes;
  late final int frameCount;
  late final int _release = (sampleRate * .34).round();
  final _latest = <int>[];
  final _boundaries = <int, Duration>{};

  CantusRenderer(
    this.controller, {
    this.sampleRate = 48000,
    this.speed = 1,
    this.transpose = 0,
    this.defaultVelocity = 72,
    this.masterGain = 1,
    this.ambience = .16,
    InstrumentBank? bank,
    Map<Voice, int> programs = const {},
  }) : bank = bank ?? InstrumentBank(),
       programs = Map.unmodifiable(programs) {
    RangeError.checkValueInInterval(sampleRate, 8000, 192000, 'sampleRate');
    RangeError.checkValueInInterval(defaultVelocity, 1, 127, 'defaultVelocity');
    if (!masterGain.isFinite ||
        masterGain < 0 ||
        masterGain > 1 ||
        !ambience.isFinite ||
        ambience < 0 ||
        ambience > 1) {
      throw ArgumentError('Expected master gain and ambience in [0, 1]');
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

  CantusRenderer withSettings({double? speed, int? transpose}) =>
      CantusRenderer(
        controller,
        sampleRate: sampleRate,
        bank: bank,
        programs: programs,
        defaultVelocity: defaultVelocity,
        masterGain: masterGain,
        ambience: ambience,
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
      final velocity = percent == null
          ? defaultVelocity
          : (percent * .9).clamp(0, 127).round();
      final start = frameAt(sound.attack.start);
      final end = frameAt(sound.end);
      if (start >= end) continue;
      longest = math.max(longest, end + _release);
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
        bank[program],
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

    final mono = Float64List(count);
    final attack = sampleRate * .003;
    for (var index = lo; index < notes.length; index++) {
      final n = notes[index];
      if (n.startFrame >= start + count) break;
      final from = math.max(start, n.startFrame);
      final to = math.min(start + count, n.endFrame + _release);
      if (from >= to || n.velocity == 0) continue;
      final gain = controller.gain(n.voice) * n.velocity / 127 * .58;
      if (gain == 0) continue;
      final len = to - from;
      mono.fillRange(0, len, 0);
      n._instrument.render(
        Float64List.sublistView(mono, 0, len),
        sampleRate,
        n.hz,
        from - n.startFrame,
        n.velocity,
      );
      for (int i = 0; i < len; i++) {
        final at = from + i;
        var sample = mono[i] * gain;
        if (at - n.startFrame < attack) sample *= (at - n.startFrame) / attack;
        if (at >= n.endFrame) {
          final t = 1 - (at - n.endFrame) / _release;
          sample *= t * t * t * t;
        }
        final j = (at - start) * 2;
        result[j] += sample * n._left;
        result[j + 1] += sample * n._right;
      }
    }
    room?.mix(result, ambience);
    // Preserve headroom when several voices meet in unison. Fade only
    // the last few milliseconds of scores that end on a sounding tone.
    final fade = sampleRate * .006;
    for (int i = 0; i < count; i++) {
      final gain =
          masterGain * math.min(1.0, (frameCount - start - i - 1) / fade);
      result[2 * i] = _limit(result[2 * i] * gain);
      result[2 * i + 1] = _limit(result[2 * i + 1] * gain);
    }
    return result;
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
  final List<Float64List> _lines;
  final _head = Int32List(8);
  final _damped = Float64List(8);
  _Room(int rate)
    : _lines = [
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
    for (int i = 0; i < stereo.length; i += 2) {
      var sum = 0.0;
      for (int k = 0; k < 8; k++) {
        final sample = _lines[k][_head[k]];
        _damped[k] += (sample - _damped[k]) * .67;
        sum += _damped[k];
      }
      final input = (stereo[i] + stereo[i + 1]) * .5;
      for (int k = 0; k < 8; k++) {
        final line = _lines[k];
        final at = _head[k];
        line[at] = input + .76 * (_damped[k] - sum * .25);
        _head[k] = at + 1 == line.length ? 0 : at + 1;
      }
      stereo[i] +=
          amount * .36 * (_damped[0] + _damped[2] - _damped[4] + _damped[6]);
      stereo[i + 1] +=
          amount * .36 * (_damped[1] - _damped[3] + _damped[5] + _damped[7]);
    }
  }
}
