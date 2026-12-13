part of '../cantus_jianpu.dart';

/// Octave dots are positive above the digit and negative below. A dash
/// sustains a note for another quarter. Rests repeat zero instead.
typedef JianpuSymbol = ({
  String digit,
  int octave,
  String accidental,
  int lines,
  int dots,
});

/// Use the relative major for minor keys. The written pitch (including its
/// letter name) determines the degree, independently of MIDI transposition.
class _Key {
  _Key(this.fifths) {
    if (fifths.abs() > 7) {
      throw UnsupportedError('Jianpu key with $fifths fifths');
    }
  }

  final int fifths;
  static const _letters = 'CDEFGAB';
  static const _names = [
    'C♭',
    'G♭',
    'D♭',
    'A♭',
    'E♭',
    'B♭',
    'F',
    'C',
    'G',
    'D',
    'A',
    'E',
    'B',
    'F♯',
    'C♯',
  ];
  String get name => _names[fifths + 7];

  int _signature(String step) {
    final order = fifths < 0 ? 'BEADGCF' : 'FCGDAEB';
    return order.indexOf(step) < fifths.abs() ? fifths.sign : 0;
  }

  // Measure-specific alterations are scoped to each printed voice and octave.
  final _alterations = <(String, int), int>{};

  ({String digit, int octave, String sign}) convert(Pitch? p) {
    if (p == null) return (digit: '0', octave: 0, sign: '');
    final distance =
        (p.octave - 4) * 7 + _letters.indexOf(p.step) - fifths * 4 % 7;
    final change = p.alter - _signature(p.step);
    if (change != change.round() || change.abs() > 2) {
      throw UnsupportedError('Unsupported Jianpu alteration: $change');
    }
    final key = (p.step, p.octave);
    final previous = _alterations[key] ?? 0;
    _alterations[key] = change.toInt();
    const signs = ['♭♭', '♭', '♮', '♯', '♯♯'];
    return (
      digit: '${distance % 7 + 1}',
      octave: (distance / 7).floor(),
      sign: change == previous ? '' : signs[change.toInt() + 2],
    );
  }
}

String _signature(Measure bar, Voice voice) {
  final attributes = bar.staffFor(voice);
  final key = _Key(attributes.key?.fifths ?? 0);
  final meter = attributes.time;
  return '1=${key.name}${meter == null ? '' : '  ${meter.beats}/${meter.beatType}'}';
}

class _Tone {
  _Tone(this.note, this.symbol, this.beat, this.details);
  final ScoreNote note;
  final JianpuSymbol symbol;
  final int beat;
  final NoteNotation? details;

  String? beam(int level) {
    for (final beam in details?.beams ?? const <Beam>[]) {
      if (beam.number == level) return beam.value;
    }
    return null;
  }
}

int _groupAt(int tick, int ppq, TimeSignature? time) {
  if (time == null) return tick ~/ ppq * ppq;
  final unit = 4 * ppq ~/ time.beatType;
  final bar = unit * time.beats;
  var start = tick ~/ bar * bar;
  for (final group in time.groups) {
    if (tick < start + unit * group) break;
    start += group * unit;
  }
  return start;
}

/// Store musical duration in ticks. A tuplet's printed value may differ
/// from its performed value. Dotted halves use two extension dashes.
Iterable<(int, _Tone)> _symbols(
  ScoreNote note,
  NoteNotation? notation,
  int ppq,
  _Key key,
  TimeSignature? time,
) sync* {
  final pitch = key.convert(note.pitch);
  final mod = notation?.timeModification;
  final actual = mod?.actual ?? 1;
  final normalTicks = ppq * (mod?.normal ?? 1);
  final nominal = note.length.toDouble() * actual / normalTicks;
  // Like the core's beat grid, bound expansion before allocating columns.
  // If a dash spans less than a tick it can collide with another symbol.
  if (nominal > 4096 || (nominal >= 2 && actual > normalTicks)) {
    throw UnsupportedError('Unrepresentable Jianpu duration for ${note.id}');
  }
  const reductions = {
    'eighth': 1,
    '16th': 2,
    '32nd': 3,
    '64th': 4,
    '128th': 5,
    '256th': 6,
  };
  var lines = reductions[notation?.type] ?? 0;
  if (notation?.type == null) {
    while (nominal * (1 << lines) < 1 && lines < 6) {
      lines++;
    }
  }
  final units = math.max(1, nominal.floor());
  var dots = notation?.dots ?? 0;
  if (nominal >= 2) {
    dots = 0;
  } else if (dots == 0) {
    final ratio = nominal * (1 << lines);
    if (ratio == 1.5) dots = 1;
    if (ratio == 1.75) dots = 2;
  }
  for (int i = 0; i < units; i++) {
    final tick = note.start + (i * normalTicks / actual).round();
    final symbol = (
      digit: i == 0 || note.pitch == null ? pitch.digit : '–',
      octave: i == 0 ? pitch.octave : 0,
      accidental: i == 0 ? pitch.sign : '',
      lines: i == 0 ? lines : 0,
      dots: i == 0 ? dots : 0,
    );
    yield (tick, _Tone(note, symbol, _groupAt(tick, ppq, time), notation));
  }
}

typedef _Span = ({Voice voice, int from, int to, String? count});

/// Pair written markings before line breaking. An unmatched stop has no
/// drawable start. It cannot be inferred from a different pitch.
class _Spans {
  final spans = <_Span>[];
  final _open = <(Voice, String, Object), int>{};
  final _extending = <(Voice, String), int>{};
  final _last = <Voice, int>{};

  void read(ScoreNote note, NoteNotation? details, int index) {
    final voice = note.voice;
    void pair(String kind, Object number, String type, {String? count}) {
      final key = (voice, kind, number);
      if (type == 'stop') {
        final first = _open.remove(key);
        if (first != null && first < index) {
          spans.add((voice: voice, from: first, to: index, count: count));
        }
      } else if (type == 'start') {
        _open[key] = index;
      }
    }

    if (details == null) return;
    for (final s in details.slurs) {
      pair('slur', s.number, s.type);
    }
    for (final tie
        in details.tied.isEmpty
            ? details.ties.map((t) => t.type)
            : details.tied.map((t) => t.type)) {
      if (note.pitch != null) pair('tie', note.pitch!, tie);
    }
    for (final t in details.tuplets) {
      pair(
        'tuplet',
        t.number,
        t.type,
        count: details.timeModification?.actual.toString(),
      );
    }
    if (details.chordRootId != null) return;
    final last = _last[voice];
    if (last != null) {
      for (final line in _extending.keys.where((k) => k.$1 == voice).toList()) {
        final lyric = note.lyrics[line.$2];
        if (note.pitch == null ||
            lyric?.extend == 'stop' ||
            (lyric?.text.isNotEmpty ?? false)) {
          final first = _extending.remove(line)!;
          final end = lyric?.extend == 'stop' && lyric!.text.isEmpty
              ? index
              : last;
          if (end > first) {
            spans.add((voice: voice, from: first, to: end, count: null));
          }
        }
      }
    }
    for (final entry in note.lyrics.entries) {
      if (entry.value.extend == 'start') _extending[(voice, entry.key)] = index;
    }
    _last[voice] = index;
  }

  void finish() {
    for (final entry in _extending.entries) {
      final voice = entry.key.$1;
      final end = _last[voice]!;
      if (end > entry.value) {
        spans.add((voice: voice, from: entry.value, to: end, count: null));
      }
    }
  }
}
