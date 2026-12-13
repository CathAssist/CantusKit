part of '../cantus_jianpu.dart';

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
    final visible = score.voices
        .where((v) => voices == null || voices.contains(v))
        .toList();
    if (voices != null && visible.length != voices.length) {
      throw ArgumentError('Unknown voice');
    }
    if (visible.isEmpty || score.measures.isEmpty) {
      return JianpuLayout._(const [], List.unmodifiable(visible), null);
    }
    // Retain room for at least one glyph even in a constrained split view.
    final fonts = _Fonts(style, math.min(style.size * scale, width / 6));
    final shared = _sharedSource(score, visible, lyricMode, lyricVoice);
    final book = _Book(score, visible, fonts, width, shared);
    return JianpuLayout._(
      List.unmodifiable(book.build()),
      List.unmodifiable(visible),
      shared,
    );
  }
}

class _Column {
  _Column(this.measure, this.tick);
  final int measure;
  final int tick;
  final tones = <Voice, List<_Tone>>{};
  late int index;
  late double left, right, weight;

  double get minimum => left + right;
}

class _Piece {
  _Piece(this.columns, this.startBar, this.endBar, this.prefix, double em) {
    pad = em * .36;
    minimum = prefix + 2 * pad;
    preferred = minimum;
    for (final col in columns) {
      minimum += col.minimum;
      preferred += math.max(col.minimum, col.weight * em * 2.35);
    }
  }

  final List<_Column> columns;
  final bool startBar, endBar;
  final double prefix;
  late final double pad;
  late double minimum, preferred;
  int get measure => columns.first.measure;
}

class _Book {
  _Book(this.score, this.voices, this.fonts, this.width, this.shared);
  final Voice? shared;
  final Score score;
  final List<Voice> voices;
  final _Fonts fonts;
  final double width;
  late final em = fonts.em;
  late final _selected = voices.toSet();
  final spans = _Spans();
  final _sizes = <(String, TextStyle, double), Size>{};
  final labels = <Voice, String>{};
  final changes = <(Voice, int), String>{};
  double gutter = 0;
  double get space => width - gutter;
  double get lyricWidth => math.min(space * .62, em * 7);
  final pieces = <_Piece>[];
  int _nextColumn = 0;

  Size measure(String value, TextStyle style, [double cap = double.infinity]) =>
      _sizes.putIfAbsent((value, style, cap), () {
        final painter = _textPainter(value, style, cap);
        final result = painter.size;
        painter.dispose();
        return result;
      });

  void _names() {
    if (voices.length < 2) return;
    for (final v in voices) {
      final part = score.parts[v.part];
      var name = part?.abbreviation ?? part?.name ?? v.part;
      if (voices.any((a) => a != v && a.part == v.part)) {
        final multi = voices.any((a) => a.part == v.part && a.staff != v.staff);
        name += multi ? ' ${v.staff}.${v.voice}' : ' ${v.voice}';
      }
      labels[v] = name;
      gutter = math.max(gutter, measure(name, fonts.name).width + em * .91);
    }
    gutter = math.min(width * .22, gutter);
  }

  void _bar(int index) {
    final bar = score.measures[index];
    final ppq = score.ticksPerQuarter;
    final keys = <Voice, _Key>{};
    double prefix = 0;
    for (final v in voices) {
      keys[v] = _Key(bar.staffFor(v).key?.fifths ?? 0);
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
    final anchors = score.columns(index, 1, minGap: 0, voices: _selected);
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
        bar.staffFor(note.voice).time,
      )) {
        final col = byTick.putIfAbsent(tick, () => _Column(index, tick));
        (col.tones[note.voice] ??= []).add(tone);
      }
    }
    final cols = byTick.values.toList()
      ..sort((a, b) => a.tick.compareTo(b.tick));
    for (final (i, col) in cols.indexed) {
      col.index = _nextColumn++;
      final until = i + 1 < cols.length ? cols[i + 1].tick : bar.length;
      col.weight = math.min(1.5, (until - col.tick) / ppq);
      double left = em * .35, right = left;
      for (final stack in col.tones.values) {
        for (final t in stack) {
          final s = t.symbol;
          final half = measure(s.digit, fonts.digit).width / 2;
          left = math.max(left, half + em * .41 * s.accidental.length);
          right = math.max(right, half + em * .25 * s.dots);
          if (t.note.start != col.tick) continue;
          spans.read(t.note, t.details, col.index);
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
      final margin = em * (.045 + .102 * col.weight);
      col.left = left + margin;
      col.right = right + margin;
    }
    // Oversize measures break at a beat where possible, then a shared
    // onset. A wrap inside a measure must never introduce a fake barline.
    final meters = {for (final v in voices) bar.staffFor(v).time};
    if (meters.length > 1) meters.remove(null);
    bool isBeat(int tick) =>
        meters.every((m) => _groupAt(tick, ppq, m) == tick);

    var start = 0;
    while (start < cols.length) {
      final inset = start == 0 ? prefix : 0.0;
      var budget = space - inset - em * .72;
      int end = start, beat = start;
      while (end < cols.length && cols[end].minimum <= budget + .001) {
        budget -= cols[end].minimum;
        end++;
        if (end < cols.length && isBeat(cols[end].tick)) beat = end;
      }
      if (end == start) {
        // A signature can be wider than the remainder on a very small screen.
        prefix = math.max(0, space - em * .72 - cols[start].minimum);
        end++;
      } else if (end != cols.length && beat > start) {
        end = beat;
      }
      pieces.add(
        _Piece(
          cols.sublist(start, end),
          start == 0,
          end == cols.length,
          start == 0 ? prefix : 0,
          em,
        ),
      );
      start = end;
    }
  }

  /// Minimize crowding and uneven lines. Only consider runs that fit their
  /// measured minima. The last line may have a little more white space.
  List<int> _breaks() {
    final n = pieces.length;
    final next = List.filled(n, n);
    final cost = List.filled(n + 1, double.infinity)..last = 0;
    for (int i = n - 1; i >= 0; i--) {
      double used = 0, natural = 0;
      for (int j = i; j < n; j++) {
        used += pieces[j].minimum;
        if (used > space + .001 && j > i) break;
        natural += pieces[j].preferred;
        final delta = (natural - space) / space;
        final badness = delta * delta * (delta > 0 ? 1.25 : 1.0);
        final value = cost[j + 1] + badness + .15;
        if (value < cost[i]) {
          next[i] = j + 1;
          cost[i] = value;
        }
      }
    }
    return next;
  }

  List<JianpuSystem> build() {
    _names();
    for (int i = 0; i < score.measures.length; i++) {
      _bar(i);
    }
    spans.finish();
    final next = _breaks();
    final systems = <JianpuSystem>[];
    final links = spans.spans.toSet().toList()
      ..sort((a, b) => a.from.compareTo(b.from));
    final active = <_Span>[];
    var cursor = 0;
    for (int i = 0; i < pieces.length; i = next[i]) {
      final group = pieces.sublist(i, next[i]);
      final from = group.first.columns.first.index;
      final to = group.last.columns.last.index;
      active.removeWhere((l) => l.to < from);
      while (cursor < links.length && links[cursor].from <= to) {
        active.add(links[cursor++]);
      }
      systems.add(_SystemBuilder(this, group).place(active));
    }
    return systems;
  }
}
