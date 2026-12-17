part of 'jianpu.dart';

/// How written lyrics are assigned to a group of staves.
enum JianpuLyricMode {
  /// Share matching verses and onsets, or follow an explicitly selected voice.
  automatic,

  /// Follow one visible singing voice, even if the other voices differ.
  shared,

  /// Keep each voice's lyrics below its own notes.
  perVoice,
}

Voice? _sharedSource(
  Score score,
  List<Voice> visible,
  JianpuLyricMode mode,
  Voice? requested,
) {
  if (mode == JianpuLyricMode.perVoice) return null;
  final singing = visible.where((v) => score.lyricLines[v]!.isNotEmpty).toSet();
  if (singing.isEmpty) return null;
  if (singing.contains(requested)) return requested;
  if (mode == JianpuLyricMode.shared || singing.length == 1) {
    return singing.first;
  }

  // A common text is insufficient for a choir with staggered entries.
  // Compare the actual syllables, their verse numbers and written anchors.
  // Keep a consistent decision across all systems and zoom levels.
  for (final bar in score.measures) {
    final reference =
        <(int, String), ({Lyric lyric, Set<int>? passes, Set<Voice> seen})>{};
    for (final n in bar.notes) {
      if (!singing.contains(n.voice)) continue;
      for (final row in n.lyrics.entries) {
        final key = (n.start, row.key);
        final word = row.value;
        final passes = score.notation[n.id]?.passes;
        final first = reference.putIfAbsent(
          key,
          () => (lyric: word, passes: passes, seen: <Voice>{}),
        );
        if (!first.seen.add(n.voice) ||
            word.text != first.lyric.text ||
            word.extend != first.lyric.extend ||
            !setEquals(word.passes, first.lyric.passes) ||
            !setEquals(passes, first.passes)) {
          return null;
        }
      }
    }
    if (reference.values.any((entry) => entry.seen.length != singing.length)) {
      return null;
    }
  }
  return singing.first;
}

/// A width-specific layout. Each system is a group of inseparable voice
/// rows. Its targets are system-local, so off-screen painters can be lazy.
class JianpuLayout {
  JianpuLayout._(this.systems, this.voices, this.lyricVoice);

  /// Resolved source of the shared lyrics. Null for per-voice lyrics or
  /// when none of the visible voices has a lyric line.
  final Voice? lyricVoice;
  final List<JianpuSystem> systems;
  final List<Voice> voices;

  factory JianpuLayout(
    Score score, {
    required double width,
    Set<Voice>? voices,
    JianpuLyricMode lyricMode = JianpuLyricMode.automatic,
    Voice? lyricVoice,
    double scale = 1,
    JianpuStyle style = const JianpuStyle(),
  }) {
    if (!width.isFinite ||
        width <= 0 ||
        !scale.isFinite ||
        scale <= 0 ||
        !style.size.isFinite ||
        style.size <= 0) {
      throw ArgumentError('Expected a positive, finite width and type size');
    }
    RangeError.checkValueInInterval(style.octaveShift, -9, 9, 'octaveShift');
    final visible = visibleVoices(score, voices);
    if (visible.isEmpty || score.measures.isEmpty) {
      return JianpuLayout._(const [], visible, null);
    }
    // Retain room for at least one glyph even in a constrained split view.
    final fonts = _Fonts(style, math.min(style.size * scale, width / 6));
    final shared = _sharedSource(score, visible, lyricMode, lyricVoice);
    final book = _Book(score, visible, fonts, width, shared);
    return JianpuLayout._(book.build(), visible, shared);
  }
}

class _Column extends ScoreColumn {
  _Column(super.measure, super.tick);
  Map<Voice, MarkStack>? marks;
  final tones = <Voice, List<_Tone>>{};
}

typedef _Piece = BarPiece<_Column>;

class _Book {
  _Book(this.score, this.voices, this.fonts, this.width, this.shared);
  final Voice? shared;
  final Score score;
  final List<Voice> voices;
  final _Fonts fonts;
  final double width;
  late final em = fonts.em;
  late final _selected = voices.toSet();
  final spans = WrittenLinks();
  final measure = ScoreTextMetrics();
  late final harmony = HarmonyLayout(measure, fonts.name);
  final labels = <Voice, String>{};
  final changes = <(Voice, int), String>{};
  double gutter = 0;
  double get space => width - gutter;
  double get lyricWidth => math.min(space * .62, em * 7);
  late final patterns = measurePatterns(score);
  int _nextColumn = 0;

  void _names() {
    if (voices.length < 2) return;
    for (final v in voices) {
      final name = voiceName(score, voices, v);
      labels[v] = name;
      gutter = math.max(gutter, measure(name, fonts.name).width + em * .91);
    }
    gutter = math.min(width * .22, gutter);
  }

  List<_Piece> _bar(int index) {
    final bar = score.measures[index];
    final ppq = score.ticksPerQuarter;
    final keys = <Voice, _Key>{};
    double prefix = 0;
    for (final v in voices) {
      keys[v] = _Key(bar.staffFor(v).key?.fifths ?? 0, fonts.style.octaveShift);
      if (index > 0 &&
          bar.staffFor(v).freeTime &&
          bar.staffFor(v).key == score.measures[index - 1].staffFor(v).key) {
        continue;
      }
      final signature = _signature(bar, v);
      if (index == 0
          ? signature != _signature(bar, voices.first)
          : signature != _signature(score.measures[index - 1], v)) {
        changes[(v, index)] = signature;
        prefix = math.max(
          prefix,
          measure(signature, fonts.mark).width + em * .65,
        );
      }
    }
    prefix = math.min(prefix, space * .4);

    // The core contributes actual beat groups and onsets, including rests.
    // Long notes add their own extension marks, even between beat groups.
    final anchors = score.columns(
      index,
      1,
      minGap: 0,
      voices: _selected,
      includeHarmonies: fonts.style.showHarmonies,
    );
    final grace = GraceColumns(_Column.new);
    final byTick = {
      for (final tick in anchors.keys)
        if (tick < bar.length) tick: _Column(index, tick),
    };
    for (final note in bar.notes) {
      if (!_selected.contains(note.voice)) continue;
      final notation = score.notation[note.id];
      for (final (tick, tone) in _symbols(
        note,
        notation,
        ppq,
        keys[note.voice]!,
        bar.staffFor(note.voice),
      )) {
        final col = notation?.grace != null
            ? grace.add(index, note, notation!)
            : byTick.putIfAbsent(tick, () => _Column(index, tick));
        (col.tones[note.voice] ??= []).add(tone);
      }
    }
    final cols = grace.merge(
      byTick.values.toList()..sort((a, b) => a.tick.compareTo(b.tick)),
    );
    for (final (i, col) in cols.indexed) {
      col.index = _nextColumn++;
      final until = i + 1 < cols.length ? cols[i + 1].tick : bar.length;
      col.weight = col.isGrace ? 0 : math.min(1.5, (until - col.tick) / ppq);
      final factor = col.isGrace ? _graceScale : 1.0;
      // Keep a recitation compact without losing its written duration. Only
      // continuation dashes can give up space, never a fresh note or lyric.
      final held =
          bar.freeTime &&
          col.tones.isNotEmpty &&
          col.tones.values.every(
            (stack) => stack.every((t) => t.symbol.digit == '–'),
          );
      double left = em * (held ? .26 : .35) * factor, right = left;
      for (final stack in col.tones.values) {
        for (final t in stack) {
          final s = t.symbol;
          final half = measure(s.digit, fonts.digit).width / 2;
          left = math.max(
            left,
            (half + em * .41 * s.accidental.length) * factor,
          );
          right = math.max(right, (half + em * .25 * s.dots) * factor);
          if (t.note.start != col.tick) continue;
          final marks = t.details?.marks;
          if (marks != null && marks.isNotEmpty) {
            final symbols = (col.marks ??= {}).putIfAbsent(
              t.note.voice,
              MarkStack.new,
            );
            symbols.add(marks);
            final markHalf = symbols.halfWidth * em * _markScale * factor;
            left = math.max(left, markHalf);
            right = math.max(right, markHalf);
          }
          if (patterns == null) spans.read(t.note, t.details, col.index);
          if (shared != null && shared != t.note.voice) continue;
          for (final lyric in t.note.lyrics.values) {
            if (lyric.text.isEmpty) continue;
            final w = measure(lyric.text, fonts.lyric, lyricWidth).width / 2;
            left = math.max(left, w);
            right = math.max(right, w);
          }
        }
        stack.sort(
          (a, b) => (bar.soundingMidi(a.note) ?? 0).compareTo(
            bar.soundingMidi(b.note) ?? 0,
          ),
        );
      }
      final margin = em * (.045 + (bar.freeTime ? 0 : .102 * col.weight));
      col.left = left + margin;
      col.right = right + margin;
    }
    final pad = em * .36;
    if (fonts.style.showHarmonies && bar.harmonies.isNotEmpty) {
      harmony.reserve(
        bar.harmoniesFor(_selected),
        byTick,
        firstWidth: space - prefix - 2 * pad,
        continuationWidth: space - 2 * pad,
      );
    }
    // Oversize measures break at a beat where possible, then a shared
    // onset. A wrap inside a measure must never introduce a fake barline.
    final meters = {for (final v in voices) bar.staffFor(v).time};
    if (meters.length > 1) meters.remove(null);
    // In free time prefer to wrap after a sustained tone, keeping the
    // shorter notes and final rest of the phrase together.
    final releases = {
      if (bar.freeTime)
        for (final n in bar.notes)
          if (_selected.contains(n.voice) && n.length >= 2 * ppq)
            n.start + n.length,
    };
    bool isBeat(int tick) => bar.freeTime
        ? releases.contains(tick)
        : meters.every((m) => groupAt(tick, ppq, m) == tick);

    return splitBar(
      cols,
      width: space,
      pad: pad,
      naturalUnit: em * 2.35,
      isBeat: isBeat,
      prefix: prefix,
    ).toList();
  }

  List<JianpuSystem> build() {
    _names();
    return reflow<_Column, JianpuSystem>(
      length: score.measures.length,
      patterns: patterns,
      measure: _bar,
      links: spans,
      breaks: (pieces) => systemBreaks(
        pieces,
        space,
        newLine: (p) =>
            p.startBar &&
            p.measure > 0 &&
            score.measures[p.measure].freeTime !=
                score.measures[p.measure - 1].freeTime,
      ),
      place: (group, active) => _SystemBuilder(this, group).place(
        <_Span>{
          // A tie and a lyric extension may share a single numbered arc.
          for (final link in active)
            (
              voice: link.voice,
              from: link.from,
              to: link.to,
              count: link.count,
            ),
        }.toList(),
      ),
    );
  }
}
