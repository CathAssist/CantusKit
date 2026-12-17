part of 'jianpu.dart';

const _markScale = .36;
typedef _Segment = ({double x, double end, double y});
typedef _Arc = ({_Segment line, bool left, bool right, String? count});
typedef _Boundary = ({double x, bool repeatStart, bool repeatEnd});

class JianpuSystem extends ScoreSystem<JianpuHit> {
  JianpuSystem._(
    this.size,
    this.firstMeasure,
    this.lastMeasure,
    this._fonts,
    super.harmonies,
    super.playback,
  );
  @override
  final Size size;
  @override
  final int firstMeasure;
  @override
  final int lastMeasure;
  final _Fonts _fonts;
  final _notes = <JianpuHit>[];
  final _labels = <ScoreLabel>[];
  final _beams = <_Segment>[];
  final _marks = <({int code, Offset origin, double unit})>[];
  final _arcs = <_Arc>[];
  final _bars = <_Boundary>[];
  final _rows = <double>[];
  @override
  late final int firstTick;
  @override
  late final int lastTick;
  double _gutter = 0;
  bool _final = false;
  @override
  late final List<JianpuHit> hits = List.unmodifiable(_notes);

  /// Whether this row needs the music font for printed note marks.
  bool get hasNoteMarks => _marks.isNotEmpty;

  @override
  double get hitPadding => _fonts.em * .17;
}

class _SystemBuilder {
  _SystemBuilder(this.book, this.group);
  final _Book book;
  final List<_Piece> group;
  late final em = book.em;
  late final _Fonts fonts = book.fonts;
  late final columns = group.expand((p) => p.columns).toList();
  late final grid = SystemGrid(group, book.gutter, book.space);
  Map<int, double> get x => grid.x;
  double get right => grid.right;
  late final JianpuSystem system;
  final _rows = <_Row>[];

  JianpuSystem place(List<_Span> links) {
    final (harmonies, start) = book.harmony.place(columns, grid, em * .55);
    var (directions, y) = placeDirections(
      book.score,
      group,
      grid,
      book.measure,
      fonts.name,
      start,
    );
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
      harmonies,
      PlaybackGrid(
        grid,
        columns,
        top: em * .2,
        bottom: y - em * .5,
        cursorWidth: em * .46,
        color: fonts.style.playhead,
      ),
    );
    system._labels.addAll(directions);
    system.firstTick = columns.first.tick;
    system.lastTick = columns.last.tick;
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
        _boundary(grid.starts[p.measure]!, p.measure, first: p == first);
      }
    }
    if (group.last.endBar) {
      final after = group.last.measure + 1;
      _boundary(right, after, last: true);
      system._final =
          after == score.measures.length ||
          group.last.measure == score.daCapoFine;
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
  final lyrics = LyricRows();
  // Only the bottom row reserves space for a shared set of lyrics.
  late final Voice? lyricVoice = book.shared == null
      ? voice
      : voice == book.voices.last
      ? book.shared
      : null;
  final levels = <_Span, int>{};
  double y = 0, top = 0, bottom = 0;
  final _marks =
      <({MarkStack stack, double x, double unit, double up, double down})>[];

  double measure(double start) {
    double above = .49, below = .49;
    for (final c in group.columns) {
      double rise = 0;
      double up = 0, down = 0;
      for (final t in c.tones[voice] ?? const <_Tone>[]) {
        final s = t.symbol;
        final factor = c.isGrace ? _graceScale : 1.0;
        final lower =
            (.49 + s.lines * .14 + math.max(0, -s.octave) * .245) * factor;
        final upper = (.49 + math.max(0, s.octave) * .245) * factor;
        if (rise > 0) rise += lower;
        final offset = rise + (c.isGrace ? _graceRise : 0);
        down = math.max(down, lower - offset);
        up = math.max(up, offset + upper);
        notes.add((tone: t, column: c, rise: rise));
        rise += upper + .04;
      }
      final marks = c.marks?[voice];
      if (marks != null) {
        final scale = _markScale * (c.isGrace ? _graceScale : 1);
        _marks.add((
          stack: marks,
          x: group.x[c.index]!,
          unit: em * scale,
          up: em * up,
          down: em * down,
        ));
        up += marks.above * scale;
        down += marks.below * scale;
      }
      above = math.max(above, up);
      below = math.max(below, down);
      if (lyricVoice == null) continue;
      lyrics.add(
        c,
        (c.tones[lyricVoice] ?? const <_Tone>[]).map((t) => t.note),
        (text) => book.measure(text, fonts.lyric, book.lyricWidth),
      );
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
    return lyrics.place(
      book.score.lyricLines[lyricVoice] ?? const <String>{},
      bottom + em * .15,
      em * .14,
    );
  }

  void place() {
    final system = group.system;
    system._rows.add(y);
    for (final m in _marks) {
      m.stack.place(
        m.x,
        y - m.up,
        y + m.down,
        m.unit,
        (code, x, y, unit) =>
            system._marks.add((code: code, origin: Offset(x, y), unit: unit)),
      );
    }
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
        center: Offset(group.grid.starts[p.measure]! + p.pad + p.prefix / 2, y),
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
      final center = Offset(
        dx,
        y - em * (p.rise + (c.isGrace ? _graceRise : 0)),
      );
      final w = math.min(c.left, c.right) * 2;
      system._notes.add(
        JianpuHit._(
          Rect.fromCenter(
            center: center,
            width: w,
            height: em * (c.isGrace ? _graceScale : 1),
          ),
          note,
          c.measure,
          c.tick,
          symbol: t.symbol,
        ),
      );
      if (p.rise == 0) principal.add(p);
    }
    for (final word in lyrics.words) {
      final c = word.column;
      system._notes.add(
        JianpuHit._(
          Rect.fromCenter(
            center: Offset(group.x[c.index]!, lyrics.heights[word.lane]!),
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
      bool grace = false;
      void finish() {
        if (from == null) return;
        group.system._beams.add((
          x: from!,
          end: until,
          y:
              y +
              em *
                  ((.49 + (level - 1) * .14) * (grace ? _graceScale : 1) -
                      (grace ? _graceRise : 0)),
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
          if (previous.column.isGrace != p.column.isGrace ||
              previous.column.measure != p.column.measure ||
              a.note.start + a.note.length != t.note.start ||
              beam == 'begin' ||
              last == 'end' ||
              (last != 'begin' && last != 'continue' && a.beat != t.beat)) {
            finish();
          }
        }
        final dx = group.x[p.column.index]!;
        grace = p.column.isGrace;
        final size = em * (grace ? _graceScale : 1);
        from ??= dx - .34 * size;
        until = dx + (.34 + .24 * t.symbol.dots) * size;
        previous = p;
      }
      finish();
    }
  }
}
