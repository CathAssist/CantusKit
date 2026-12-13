part of '../cantus_jianpu.dart';

typedef _Segment = ({double x, double end, double y});
typedef _Arc = ({_Segment line, bool left, bool right, String? count});
typedef _Boundary = ({double x, bool repeatStart, bool repeatEnd});
typedef _Label = ({String text, Offset center, double width, TextStyle style});

class JianpuSystem {
  JianpuSystem._(this.size, this.firstMeasure, this.lastMeasure, this._fonts);
  final Size size;
  final int firstMeasure;
  final int lastMeasure;
  final _Fonts _fonts;
  final _notes = <JianpuHit>[];
  final _labels = <_Label>[];
  final _beams = <_Segment>[];
  final _arcs = <_Arc>[];
  final _bars = <_Boundary>[];
  final _rows = <double>[];
  late int _firstTick;
  late int _lastTick;
  double _gutter = 0;
  bool _final = false;
  late final List<JianpuHit> hits = List.unmodifiable(_notes);

  /// Prefer the printed bounds. Use the nearest center in the touch padding.
  JianpuHit? hitTest(Offset point) {
    JianpuHit? best;
    var distance = double.infinity;
    for (final hit in hits) {
      if (hit.rect.contains(point)) return hit;
      if (!hit.rect.inflate(_fonts.em * .17).contains(point)) continue;
      final d = (point - hit.rect.center).distanceSquared;
      if (d < distance) {
        distance = d;
        best = hit;
      }
    }
    return best;
  }
}

class _SystemBuilder {
  _SystemBuilder(this.book, this.group);
  final _Book book;
  final List<_Piece> group;
  late final em = book.em;
  late final _Fonts fonts = book.fonts;
  late final columns = group.expand((p) => p.columns).toList();
  final x = <int, double>{};
  final _starts = <int, double>{};
  double right = 0;
  late final JianpuSystem system;
  final _rows = <_Row>[];

  JianpuSystem place(List<_Span> links) {
    final minimum = group.fold<double>(0, (sum, p) => sum + p.minimum);
    final weight = columns.fold<double>(0, (sum, c) => sum + c.weight);
    final extra = math.max(0.0, book.space - minimum) / weight;
    var cursor = book.gutter;
    for (final p in group) {
      _starts[p.measure] = cursor;
      cursor += p.pad + p.prefix;
      for (final c in p.columns) {
        final slack = extra * c.weight;
        x[c.index] = cursor + c.left + slack / 2;
        cursor += c.minimum + slack;
      }
      cursor += p.pad;
    }
    right = cursor;
    double y = em * .55;
    for (final voice in book.voices) {
      final row = _Row(
        this,
        voice,
        links.where((l) => l.voice == voice).toList(),
      );
      _rows.add(row);
      y = row.measure(y) + em * .76;
    }
    system = JianpuSystem._(
      Size(book.width, y + em * .5),
      group.first.measure,
      group.last.measure,
      fonts,
    );
    system._firstTick = columns.first.tick;
    system._lastTick = columns.last.tick;
    system._gutter = book.gutter;
    final score = book.score;
    final first = group.first;
    if (first.startBar && first.measure > 0) {
      final label =
          score.measures[first.measure].number ?? '${first.measure + 1}';
      final w = math.min(em * 2.0, book.measure(label, fonts.index).width);
      system._labels.add((
        text: label,
        center: Offset(math.max(w / 2, book.gutter - em * .08), em * .25),
        width: w + .5,
        style: fonts.index,
      ));
    }
    for (final p in group) {
      if (p.startBar) {
        _boundary(_starts[p.measure]!, p.measure, first: p == first);
      }
    }
    if (group.last.endBar) {
      final after = group.last.measure + 1;
      _boundary(right, after, last: true);
      system._final = after == score.measures.length;
    }
    for (final row in _rows) {
      row.place();
    }
    return system;
  }

  void _boundary(
    double x,
    int measure, {
    bool first = false,
    bool last = false,
  }) {
    final repeats = book.score.repeats;
    system._bars.add((
      x: x,
      repeatStart: !last && repeats.any((r) => r.start == measure),
      repeatEnd: !first && repeats.any((r) => r.end == measure),
    ));
  }
}

typedef _Placement = ({_Tone tone, _Column column, double rise});

class _Row {
  _Row(this.group, this.voice, this.links);
  final _SystemBuilder group;
  final Voice voice;
  final List<_Span> links;
  late final book = group.book;
  late final fonts = book.fonts;
  late final em = book.em;
  final notes = <_Placement>[];
  // Chord tones can carry distinct words for the same verse at one onset.
  final heights = <(String, int), double>{};
  final words =
      <({ScoreNote note, _Column column, (String, int) lane, Size size})>[];
  // Only the bottom row reserves space for a shared set of lyrics.
  late final Voice? lyricVoice = book.shared == null
      ? voice
      : voice == book.voices.last
      ? book.shared
      : null;
  final levels = <_Span, int>{};
  double y = 0, top = 0, bottom = 0;

  double measure(double start) {
    double above = .49, below = .49;
    for (final c in group.columns) {
      double rise = 0;
      for (final t in c.tones[voice] ?? const <_Tone>[]) {
        final s = t.symbol;
        final lower = .49 + s.lines * .14 + math.max(0, -s.octave) * .245;
        final upper = .49 + math.max(0, s.octave) * .245;
        if (rise > 0) rise += lower;
        below = math.max(below, lower - rise);
        above = math.max(above, rise + upper);
        notes.add((tone: t, column: c, rise: rise));
        rise += upper + .04;
      }
      if (lyricVoice == null) continue;
      final counts = <String, int>{};
      for (final t in c.tones[lyricVoice] ?? const <_Tone>[]) {
        if (t.note.start != c.tick) continue;
        for (final l in t.note.lyrics.entries) {
          if (l.value.text.isEmpty) continue;
          final size = book.measure(l.value.text, fonts.lyric, book.lyricWidth);
          final index = counts[l.key] ?? 0;
          counts[l.key] = index + 1;
          final lane = (l.key, index);
          heights[lane] = math.max(heights[lane] ?? 0, size.height);
          words.add((note: t.note, column: c, lane: lane, size: size));
        }
      }
    }
    // Nested slurs occupy separate lanes above the entire chord stack.
    links.sort((a, b) => (a.to - a.from).compareTo(b.to - b.from));
    int lanes = 0;
    for (final link in links) {
      int level = 0;
      for (final other in levels.entries) {
        if (link.from < other.key.to && other.key.from < link.to) {
          level = math.max(level, other.value + 1);
        }
      }
      lanes = math.max(lanes, level + 1);
      levels[link] = level;
    }
    top = start + (lanes == 0 ? 0 : em * (.48 + .29 * (lanes - 1)));
    if (links.any((l) => l.count != null)) top += em * .28;
    y = top + em * above;
    bottom = y + em * below;
    double end = bottom + em * .15;
    for (final line in book.score.lyricLines[lyricVoice] ?? const <String>{}) {
      for (var index = 0; ; index++) {
        final lane = (line, index);
        final h = heights[lane];
        if (h == null) break;
        heights[lane] = end + h / 2;
        end += h + em * .14;
      }
    }
    return end;
  }

  void place() {
    final system = group.system;
    system._rows.add(y);
    final name = book.labels[voice];
    if (name != null) {
      final w = book.gutter - em * .62;
      system._labels.add((
        text: name,
        center: Offset(w / 2, y),
        width: w,
        style: fonts.name,
      ));
    }
    for (final p in group.group) {
      if (p.prefix == 0) continue;
      final mark = book.changes[(voice, p.measure)];
      if (mark == null) continue;
      system._labels.add((
        text: mark,
        center: Offset(group._starts[p.measure]! + p.pad + p.prefix / 2, y),
        width: p.prefix,
        style: fonts.mark,
      ));
    }
    final principal = <_Placement>[];
    for (final p in notes) {
      final t = p.tone;
      final note = t.note;
      final c = p.column;
      final dx = group.x[c.index]!;
      final center = Offset(dx, y - em * p.rise);
      final w = math.min(c.left, c.right) * 2;
      system._notes.add(
        JianpuHit._(
          Rect.fromCenter(center: center, width: w, height: em),
          note,
          c.measure,
          c.tick,
          symbol: t.symbol,
        ),
      );
      if (p.rise == 0) principal.add(p);
    }
    for (final word in words) {
      final c = word.column;
      system._notes.add(
        JianpuHit._(
          Rect.fromCenter(
            center: Offset(group.x[c.index]!, heights[word.lane]!),
            width: word.size.width,
            height: word.size.height,
          ),
          word.note,
          c.measure,
          c.tick,
          lyricLine: word.lane.$1,
        ),
      );
    }
    _underline(principal);
    for (final link in links) {
      final a = group.x[link.from], b = group.x[link.to];
      final start = a ?? book.gutter + em * .13;
      final end = b ?? group.right - em * .13;
      system._arcs.add((
        line: (x: start, end: end, y: top - em * (.03 + levels[link]! * .29)),
        left: a != null,
        right: b != null,
        count: link.count,
      ));
    }
  }

  void _underline(List<_Placement> row) {
    final maxLines = row.fold<int>(
      0,
      (n, p) => math.max(n, p.tone.symbol.lines),
    );
    for (int level = 1; level <= maxLines; level++) {
      double? from;
      double until = 0;
      void finish() {
        if (from == null) return;
        group.system._beams.add((
          x: from!,
          end: until,
          y: y + em * (.49 + (level - 1) * .14),
        ));
        from = null;
      }

      _Placement? previous;
      for (final p in row) {
        final t = p.tone;
        if (t.symbol.lines < level) {
          finish();
          previous = null;
          continue;
        }
        if (previous != null) {
          final a = previous.tone;
          final beam = t.beam(level);
          final last = a.beam(level);
          if (previous.column.measure != p.column.measure ||
              a.note.start + a.note.length != t.note.start ||
              beam == 'begin' ||
              last == 'end' ||
              (last != 'begin' && last != 'continue' && a.beat != t.beat)) {
            finish();
          }
        }
        final dx = group.x[p.column.index]!;
        from ??= dx - .34 * em;
        until = dx + (.34 + .24 * t.symbol.dots) * em;
        previous = p;
      }
      finish();
    }
  }
}
