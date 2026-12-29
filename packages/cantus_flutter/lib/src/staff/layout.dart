part of 'staff.dart';

/// Layout for a particular logical width, scale and voice selection.
/// Each visible voice has its own staff, even for a multi-voice XML part.
class StaffLayout {
  StaffLayout._(this.systems, this.voices, this.lyricVoice);

  /// The shared lyric source, or null for separate or absent lyrics.
  final Voice? lyricVoice;
  final List<StaffSystem> systems;
  final List<Voice> voices;

  factory StaffLayout(
    Score score, {
    required double width,
    Set<Voice>? voices,
    JianpuLyricMode lyricMode = JianpuLyricMode.automatic,
    Voice? lyricVoice,
    double scale = 1,
    StaffStyle style = const StaffStyle(),
  }) {
    if (!width.isFinite ||
        width <= 0 ||
        !scale.isFinite ||
        scale <= 0 ||
        !style.space.isFinite ||
        style.space <= 0) {
      throw ArgumentError('Expected a positive, finite width and staff space');
    }
    final visible = visibleVoices(score, voices);
    if (visible.isEmpty || score.measures.isEmpty) {
      return StaffLayout._(const [], visible, null);
    }
    final shared = sharedLyricSource(score, visible, lyricMode, lyricVoice);
    final book = _Book(score, visible, width, style, scale, shared);
    return StaffLayout._(book.build(), visible, shared);
  }
}

class _Column extends ScoreColumn {
  _Column(super.measure, super.tick);
  final chords = <Voice, _Chord>{};
  Map<Voice, _Signature>? clefs;
}

typedef _Piece = BarPiece<_Column>;

class _Prefix {
  _Prefix(this.signature, _Signature? previous)
    : meter = signature.sameMeter(previous) ? null : signature.meter,
      oldKey = previous?.fifths ?? 0 {
    if (oldKey != signature.fifths) {
      final first = oldKey.sign == signature.fifths.sign
          ? signature.fifths.abs()
          : 0;
      for (var i = first; i < oldKey.abs(); i++) {
        cancelled.add(signature.keyStep(i, oldKey));
      }
    }
  }
  final _Signature signature;
  final int oldKey;
  final TimeSignature? meter;
  final cancelled = <int>[];
  double get keyWidth =>
      signature.fifths.abs() * (signature.fifths < 0 ? 1.02 : 1.13);
  double get meterWidth => meter == null
      ? 0
      : 1.88 *
                math.max(
                  meter!.beats.toString().length,
                  meter!.beatType.toString().length,
                ) +
            .65;
  double get continuationWidth => 3.94 + keyWidth;
  double get width => continuationWidth + cancelled.length * .91 + meterWidth;
}

class _Book {
  _Book(
    this.score,
    this.voices,
    this.width,
    this.style,
    this.scale,
    this.shared,
  );
  final Voice? shared;
  final Score score;
  final List<Voice> voices;
  final double width, scale;
  final StaffStyle style;
  late final selected = voices.toSet();
  final signatures = <Map<Voice, _Prefix>>[];
  final widths = <({double first, double continuation})>[];
  final changes = <int>{};
  final links = WrittenLinks();
  var _previous = <Voice, _Accidentals>{};
  final _after = <int, Map<Voice, _Accidentals>>{};
  var _tied = <(Voice, Pitch)>{};
  final endpoints = <String, ({_Chord chord, _Head head})>{};
  late final patterns = measurePatterns(score);
  final labels = <Voice, String>{};
  int _next = 0;
  double gutter = 0;
  late final double unit;
  late final LyricSpacing lyrics;
  late final double total = width / unit;
  late final lyric = TextStyle(
    fontFamily: style.lyricFamily,
    fontSize: unit * 1.84,
    height: 1.16,
    color: style.lyricInk,
  );
  late final name = TextStyle(
    fontFamily: style.noteFamily,
    fontSize: unit * 1.52,
    height: 1.05,
    color: style.secondary,
    fontWeight: FontWeight.w600,
  );
  late final number = name.copyWith(
    fontSize: unit * 1.2,
    fontWeight: FontWeight.w500,
  );
  late final measure = ScoreTextMetrics(unit);
  late final harmony = HarmonyLayout(measure, name);

  double prefixWidth(_Piece piece) {
    final w = widths[piece.measure];
    return piece.startBar ? w.first : w.continuation;
  }

  void _prepare() {
    double widest = 0;
    var hasRecitation = false;
    for (final (i, bar) in score.measures.indexed) {
      if (bar.freeTime) hasRecitation = true;
      final original = patterns?[i] ?? i;
      if (original != i) {
        signatures.add(signatures[original]);
        widths.add(widths[original]);
        continue;
      }
      final map = <Voice, _Prefix>{};
      for (final voice in voices) {
        final s = _Signature(bar.staffFor(voice));
        final prior = i == 0 ? null : score.measures[i - 1];
        final prev = prior == null
            ? null
            : prior.clefChanges.isEmpty
            ? signatures.last[voice]!.signature
            : _Signature(prior.staffAt(voice, prior.length - 1));
        if (prev != null && !s.matches(prev)) changes.add(i);
        map[voice] = _Prefix(s, prev);
      }
      signatures.add(map);
      widths.add((
        first: map.values.map((p) => p.width).reduce(math.max),
        continuation: map.values
            .map((p) => p.continuationWidth)
            .reduce(math.max),
      ));
      widest = math.max(widest, widths.last.first);
    }
    // Keep an entire signature and at least one note in a narrow split pane.
    unit = math.min(
      style.space * scale,
      width / (widest + (voices.length > 1 ? 15 : 10)),
    );
    if (voices.length > 1) {
      for (final v in voices) {
        final text = voiceName(score, voices, v);
        labels[v] = text;
        gutter = math.max(gutter, measure(text, name).width + 2.0);
      }
      gutter = math.min(gutter, math.min(total * .19, total - widest - 9));
    }
    // A reciting tone can carry a whole phrase in one lyric.
    lyrics = LyricSpacing(
      score,
      measure,
      lyric,
      math.min(hasRecitation ? 16.0 : 12.0, (total - widest - gutter) * .58),
    );
  }

  List<_Piece> _bar(int i) {
    final bar = score.measures[i];
    final ppq = score.ticksPerQuarter;
    final pattern = patterns;
    if (pattern != null && i > 0) _previous = _after[pattern[i - 1]]!;
    final states = {
      for (final v in voices)
        v: _Accidentals(signatures[i][v]!.signature, _previous[v]),
    };
    _previous = states;
    if (pattern != null && pattern[i] == i) _after[i] = states;
    final starts = <(Voice, Pitch)>{};
    final anchors = score.columnTicks(
      i,
      voices: selected,
      includeHarmonies: style.showHarmonies,
    );
    final marks = style.showHarmonies
        ? bar.harmoniesFor(selected)
        : const <HarmonyMark>[];
    final grace = GraceColumns(_Column.new);
    final columns = <int, _Column>{0: _Column(i, 0)};
    final clefs = <int, Map<Voice, _Signature>>{};
    for (final change in bar.clefChanges) {
      if (change.tick == bar.length) continue;
      for (final v in voices) {
        if (v.part != change.staff.part || v.staff != change.staff.staff) {
          continue;
        }
        columns.putIfAbsent(change.tick, () => _Column(i, change.tick));
        (clefs[change.tick] ??= {})[v] = _Signature(
          bar.staffFor(v).withClef(change.clef),
        );
      }
    }
    for (final w in bar.wordsFor(selected)) {
      if (w.tick < bar.length) {
        columns.putIfAbsent(w.tick, () => _Column(i, w.tick));
      }
    }
    for (final mark in marks) {
      columns.putIfAbsent(mark.tick, () => _Column(i, mark.tick));
    }
    for (final note in bar.notes) {
      final state = states[note.voice];
      if (state == null) continue;
      final detail = score.notation[note.id];
      final col = detail?.grace != null
          ? grace.add(i, note, detail!)
          : columns.putIfAbsent(note.start, () => _Column(i, note.start));
      final chord = col.chords.putIfAbsent(
        note.voice,
        () => _Chord(col, detail, ppq, state.signature),
      );
      final pitch = note.pitch;
      final value = _duration(note, detail, ppq);
      final continuation =
          note.start == 0 &&
          _tied.contains((note.voice, pitch)) &&
          (detail?.ties.any((t) => t.type == 'stop') ?? false);
      if (pitch != null &&
          note.start + note.length == bar.length &&
          (detail?.ties.any((t) => t.type == 'start') ?? false)) {
        starts.add((note.voice, pitch));
      }
      chord.heads.add(
        _Head(
          note,
          pitch == null
              ? null
              : (clefs.isEmpty
                        ? state.signature
                        : _Signature(bar.staffAt(note.voice, note.start)))
                    .step(pitch),
          pitch == null ? null : state.read(pitch, detail, continuation),
          value.type,
          value.dots,
        ),
      );
    }
    _tied = starts;
    final ticks = clefs.isEmpty ? anchors : (columns.keys.toList()..sort());
    final cols = grace.merge([for (final tick in ticks) ?columns[tick]]);
    // Read links in source order, before sorting chord tones by height.
    for (final col in cols) {
      col.index = _next++;
      col.clefs = clefs.remove(col.tick);
      for (final chord in col.chords.values) {
        for (final h in chord.heads) {
          final notation = score.notation[h.note.id];
          if (notation != null && notation.marks.isNotEmpty) {
            (chord.marks ??= MarkStack()).add(
              notation.marks,
              onStem: chord.hasStem && chord.flags == 0 && !col.isGrace,
            );
          }
          if (patterns == null) links.read(h.note, notation, col.index);
          if (notation != null &&
              (notation.slurs.isNotEmpty ||
                  notation.tied.isNotEmpty ||
                  notation.ties.isNotEmpty ||
                  notation.tuplets.isNotEmpty)) {
            endpoints[h.note.id] = (chord: chord, head: h);
          }
        }
      }
    }
    for (final voice in voices) {
      final row = [for (final col in cols) ?col.chords[voice]];
      for (final chord in row) {
        chord.heads.sort((a, b) => a.y.compareTo(b.y));
      }
      for (final group in _groups(row)) {
        final forced = group.map((n) => n.forced).nonNulls.firstOrNull;
        // Weight the outside notes of the beam, which determine its slope.
        double distance(_Chord n) => n.high + n.low - 4;
        final balance = group.fold<double>(
          distance(group.first) + distance(group.last),
          (sum, n) => sum + distance(n),
        );
        final up = forced ?? (balance > 0);
        for (final n in group) {
          n.up = up;
          n.beamed = group.length > 1;
        }
      }
    }
    for (final (k, col) in cols.indexed) {
      final until = k + 1 < cols.length ? cols[k + 1].tick : bar.length;
      col.weight = col.isGrace
          ? 0
          : math.sqrt((until - col.tick) / ppq).clamp(.42, 2.0);
      col.left = col.isGrace ? .58 : .78;
      col.right = col.left;
      for (final chord in col.chords.values) {
        chord.arrange();
        final marks = chord.marks;
        if (marks != null) {
          final half = marks.halfWidth * chord.scale;
          col.left = math.max(col.left, half);
          col.right = math.max(col.right, half);
        }
        for (final h in chord.heads) {
          final half = h.width / 2;
          col.left = math.max(
            col.left,
            math.max(half - h.shift, h.signOffset) + .32,
          );
          col.right = math.max(col.right, half + h.shift + h.dots * .59 + .36);
          if (shared != null && shared != h.note.voice) continue;
          if (h.note.lyrics.isEmpty) continue;
          final w = lyrics.halfWidth(col, h.note) + .23;
          col.left = math.max(col.left, w);
          col.right = math.max(col.right, w);
        }
        if (chord.flags > 0 && chord.up && !chord.beamed) {
          col.right = math.max(col.right, 1.91 * chord.scale);
        }
      }
    }
    final available = total - gutter - widths[i].first;
    final continuation = total - gutter - widths[i].continuation;
    final pad = _pad(i);
    harmony.reserve(
      marks,
      columns,
      firstWidth: available - 2 * pad,
      continuationWidth: continuation - 2 * pad,
    );
    for (final col in cols) {
      if (col.clefs != null) col.left += _clefWidth;
    }
    final breaks = <int>{};
    if (bar.freeTime) lyrics.reserve(cols, available - 2 * pad, links, breaks);
    if (cols.first.minimum + 2 * pad > available + .001 ||
        cols.any((c) => c.minimum + 2 * pad > continuation + .001)) {
      throw UnsupportedError(
        'Insufficient width for a staff column in measure ${i + 1}',
      );
    }
    final meters = {for (final s in states.values) s.signature.meter};
    return splitBar(
      cols,
      width: available,
      continuationWidth: continuation,
      pad: pad,
      naturalUnit: 4.25,
      isBeat: (t) => bar.freeTime
          ? breaks.contains(t)
          : meters.every((m) => groupAt(t, ppq, m) == t),
    ).toList();
  }

  double _pad(int i) =>
      score.repeats.any((r) => r.start == i || r.end == i + 1) ? 1.62 : .82;

  List<StaffSystem> build() {
    _prepare();
    return reflow<_Column, StaffSystem>(
      length: score.measures.length,
      patterns: patterns,
      measure: _bar,
      links: links,
      breaks: (pieces) => systemBreaks(
        pieces,
        total - gutter,
        inset: prefixWidth,
        newLine: (p) => p.startBar && changes.contains(p.measure),
      ),
      place: (group, active) => _SystemBuilder(this, group).build(active),
    );
  }
}
