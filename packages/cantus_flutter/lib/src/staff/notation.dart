part of 'staff.dart';

// SMuFL glyph origins are on the reference staff line. Coordinates throughout
// the engraver are in staff spaces, positive down from the top line.
const _graceScale = .68;
const _clefWidth = 2.85;
const _letters = 'CDEFGAB';
const _types = [
  'breve',
  'whole',
  'half',
  'quarter',
  'eighth',
  '16th',
  '32nd',
  '64th',
  '128th',
  '256th',
];
const _restWidths = [
  .5,
  1.132,
  1.132,
  1.08,
  1.0,
  1.28,
  1.452,
  1.696,
  1.94,
  2.2,
];
const _signGlyphs = [0xe264, 0xe260, 0xe261, 0xe262, 0xe263];
const _signWidths = [1.65, .904, .672, .996, 1.0];
int _glyph(StaffSymbol symbol) {
  final n = _types.indexOf(symbol.type);
  if (symbol.step == null) return 0xe4e2 + n;
  return n == 0 ? 0xe0a0 : 0xe0a1 + math.min(3, n);
}

double _headWidth(int index, bool rest) => rest
    ? _restWidths[index]
    : index == 0
    ? 2.4
    : index == 1
    ? 1.688
    : 1.18;

class _Signature {
  _Signature(StaffAttributes a)
    : clef = a.clef ?? (sign: 'G', line: 2, octaveChange: 0),
      fifths = a.key?.fifths ?? 0,
      meter = a.time,
      freeTime = a.freeTime {
    final (ref, normalLine, code) = switch (clef.sign) {
      'G' => (32, 2, 0xe050), // G4
      'F' => (24, 4, 0xe062), // F3
      'C' => (28, 3, 0xe05c), // C4
      _ => throw UnsupportedError('Unsupported clef: ${clef.sign}'),
    };
    line = clef.line ?? normalLine;
    if (line < 1 ||
        line > 5 ||
        fifths.abs() > 7 ||
        clef.octaveChange.abs() > 2) {
      throw UnsupportedError('Unsupported staff signature');
    }
    bottom = ref - 2 * (line - 1) + 7 * clef.octaveChange;
    glyph = code;
  }
  final Clef clef;
  final int fifths;
  final TimeSignature? meter;
  final bool freeTime;
  late final int bottom, line, glyph;
  int step(Pitch pitch) =>
      7 * pitch.octave + _letters.indexOf(pitch.step) - bottom;
  int keyAlter(String step) {
    final order = fifths < 0 ? 'BEADGCF' : 'FCGDAEB';
    return order.indexOf(step) < fifths.abs() ? fifths.sign : 0;
  }

  int keyStep(int i, int key) {
    final letter = (key < 0 ? 'BEADGCF' : 'FCGDAEB')[i];
    final low =
        switch (clef.sign) {
          'F' => 1,
          'C' => 2,
          _ => 3,
        } -
        (key < 0 ? 2 : 0);
    return low + (_letters.indexOf(letter) - bottom - low) % 7;
  }

  bool sameMeter(_Signature? other) =>
      freeTime == (other?.freeTime ?? false) &&
      meter?.beats == other?.meter?.beats &&
      meter?.beatType == other?.meter?.beatType;
  bool matches(_Signature other) =>
      clef == other.clef && fifths == other.fifths && sameMeter(other);
}

// Accidentals reset by measure, voice and octave. A continuation of a
// sounding tie does not re-state the altered pitch at the next barline.
class _Accidentals {
  _Accidentals(this.signature, _Accidentals? last)
    : _previous = last != null && last.signature.fifths == signature.fifths
          ? last._active
          : const {};
  final Map<int, int> _previous;
  final _Signature signature;
  final _active = <int, int>{};
  int? read(Pitch pitch, NoteNotation? notation, bool incoming) {
    // Key by absolute letter and octave so a clef change cannot reset or
    // transfer an accidental to a different pitch on the same staff line.
    final step = 7 * pitch.octave + _letters.indexOf(pitch.step);
    final alter = pitch.alter;
    if (alter != alter.round() || alter.abs() > 2) {
      throw UnsupportedError('Staff alteration $alter');
    }
    final previous = _active[step] ?? signature.keyAlter(pitch.step);
    final explicit = notation?.accidental;
    if (explicit == null && incoming) return null;
    // Restore the signature explicitly after a change in the preceding bar.
    final courtesy =
        !_active.containsKey(step) &&
        _previous.containsKey(step) &&
        _previous[step] != alter;
    _active[step] = alter.toInt();
    return explicit != null || previous != alter || courtesy
        ? alter.toInt()
        : null;
  }
}

({int type, int dots}) _duration(ScoreNote n, NoteNotation? detail, int ppq) {
  final type = detail?.type ?? (detail?.grace != null ? 'eighth' : null);
  final dots = detail?.dots ?? 0;
  if (dots > 4) throw UnsupportedError('Too many dots for ${n.id}');
  if (type != null) {
    final index = _types.indexOf(type);
    if (index < 0) throw UnsupportedError('Unsupported staff value: $type');
    return (type: index, dots: dots);
  }
  final mod = detail?.timeModification;
  final quarters = n.length / ppq * (mod?.actual ?? 1) / (mod?.normal ?? 1);
  for (var i = 0; i < _types.length; i++) {
    final value = 8 / (1 << i);
    for (var j = 0; j <= 4; j++) {
      if ((quarters - value * (2 - 1 / (1 << j))).abs() < 1e-8) {
        return (type: i, dots: j);
      }
    }
  }
  throw UnsupportedError('Missing written duration for ${n.id}');
}

class _Head {
  _Head(this.note, this.step, this.accidental, this.type, this.dots);
  final ScoreNote note;
  final int? step, accidental;
  final int type, dots;
  double shift = 0, signOffset = 0;
  double get y => step == null ? (type == 1 ? 1 : 2) : 4 - step! / 2;
  double get width =>
      _headWidth(type, step == null) * (note.length == 0 ? _graceScale : 1);
}

/// A stem and its chord tones. Beams are resolved after the line break.
class _Chord {
  _Chord(this.column, this.details, int ppq, _Signature signature)
    : beat = signature.freeTime
          ? column.tick
          : groupAt(column.tick, ppq, signature.meter),
      halfBar =
          signature.meter?.beats == 4 &&
              signature.meter?.beatType == 4 &&
              signature.meter?.groups.length == 4 &&
              details?.timeModification == null
          ? column.tick ~/ (2 * ppq)
          : null;
  final _Column column;
  final NoteNotation? details;
  final int beat;
  final int? halfBar;
  final heads = <_Head>[];
  MarkStack? marks;
  late double markTop, markBottom;
  bool up = true, beamed = false;
  late double x, stemY;
  double get scale => column.isGrace ? _graceScale : 1;
  double get stemX => x + (up ? .53 : -.53) * scale;
  double get high => heads.first.y;
  double get low => heads.last.y;
  bool get hasStem =>
      heads.first.step != null &&
      heads.first.type > 1 &&
      details?.stem != 'none';
  int get flags => hasStem ? math.max(0, heads.first.type - 3) : 0;
  bool? get forced => switch (details?.stem) {
    'up' => true,
    'down' => false,
    _ => null,
  };
  String? beam(int level) {
    for (final mark in details?.beams ?? const <Beam>[]) {
      if (mark.number == level) return mark.value;
    }
    return null;
  }

  void arrange() {
    // Adjacent seconds alternate sides of the stem, with the outermost
    // note on its conventional side.
    final sorted = up ? heads.reversed : heads;
    _Head? prev;
    for (final h in sorted) {
      if (prev != null && (prev.y - h.y).abs() < 1 && prev.shift == 0) {
        h.shift = (up ? 1.06 : -1.06) * scale;
      }
      prev = h;
    }
    final left = heads.map((h) => h.width / 2 - h.shift).reduce(math.max);
    final columns = <double>[];
    for (final h in heads) {
      final sign = h.accidental;
      if (sign == null) continue;
      var slot = columns.indexWhere((y) => h.y - y >= 3);
      if (slot < 0) {
        slot = columns.length;
        columns.add(h.y);
      } else {
        columns[slot] = h.y;
      }
      h.signOffset = left + (.26 + 1.92 * slot + _signWidths[sign + 2]) * scale;
    }
  }
}

bool _join(_Chord a, _Chord b, int level) {
  if (a.flags < level ||
      b.flags < level ||
      a.column.isGrace != b.column.isGrace ||
      b.column.clefs?.containsKey(b.heads.first.note.voice) == true ||
      a.column.measure != b.column.measure ||
      a.column.tick + a.heads.first.note.length != b.column.tick) {
    return false;
  }
  final first = a.beam(level), next = b.beam(level);
  if (first == 'end' ||
      next == 'begin' ||
      (first?.endsWith('hook') ?? false) ||
      (next?.endsWith('hook') ?? false)) {
    return false;
  }
  return first == 'begin' ||
      first == 'continue' ||
      next == 'continue' ||
      next == 'end' ||
      a.beat == b.beat ||
      // In common time, uninterrupted eighths may span two beats. Preserve
      // explicit breaks, shorter subdivisions and compound beat groups.
      (a.flags == 1 &&
          b.flags == 1 &&
          a.halfBar != null &&
          a.halfBar == b.halfBar);
}

// Resolve stem directions before measuring the bar so a beamed note
// reserves no space for a detached flag. Re-use the grouping on each row.
Iterable<List<_Chord>> _groups(List<_Chord> chords) sync* {
  for (int i = 0; i < chords.length;) {
    final c = chords[i++];
    if (!c.hasStem) {
      yield [c];
      continue;
    }
    final group = [c];
    var forced = c.forced;
    while (i < chords.length && _join(group.last, chords[i], 1)) {
      final next = chords[i];
      if (forced != null && next.forced != null && forced != next.forced) {
        break;
      }
      forced ??= next.forced;
      group.add(next);
      i++;
    }
    yield group;
  }
}
