part of 'staff.dart';

typedef _Mark = ({int code, Offset origin, double scale});

/// One group of staves. The hit rectangles are in logical pixels. The
/// stored drawing is independent of the playback cursor.
class StaffSystem extends ScoreSystem<StaffHit> {
  StaffSystem._(
    this.size,
    this.firstMeasure,
    this.lastMeasure,
    this.firstTick,
    this.lastTick,
    this._unit,
    this._style,
    this._lyrics,
    this._rows,
    this.hits,
    this._endings,
    super.harmonies,
    super.playback,
  );
  @override
  final Size size;
  final List<EndingBracket> _endings;
  @override
  final int firstMeasure;
  @override
  final int lastMeasure;
  @override
  final int firstTick;
  @override
  final int lastTick;
  @override
  final List<StaffHit> hits;
  final double _unit;
  final StaffStyle _style;
  final TextStyle _lyrics;
  final List<_Drawing> _rows;
  @override
  double get hitPadding => _unit * .56;
}

/// A compact display list, relative to the top staff line.
class _Drawing {
  final marks = <_Mark>[];
  final labels = <ScoreLabel>[];
  final rules = ScorePath();
  final shapes = <ScorePath>[];
  double y = 0;
  void mark(int code, double x, double y, [double scale = 1]) =>
      marks.add((code: code, origin: Offset(x, y), scale: scale));
  void text(String text, double x, double y, double width, TextStyle style) =>
      labels.add((
        text: text,
        center: Offset(x, y),
        width: width,
        style: style,
      ));
  void horizontal(double x, double x2, double y, double stroke) =>
      rules.addRect(Rect.fromLTRB(x, y - stroke / 2, x2, y + stroke / 2));
  void vertical(double x, double y, double y2, double stroke) => rules.addRect(
    Rect.fromLTRB(
      x - stroke / 2,
      math.min(y, y2),
      x + stroke / 2,
      math.max(y, y2),
    ),
  );
}

class _SystemBuilder {
  _SystemBuilder(this.book, this.group);
  final _Book book;
  final List<_Piece> group;
  late final columns = group.expand((p) => p.columns).toList();
  late final inset = book.gutter + book.prefixWidth(group.first);
  late final grid = SystemGrid(group, inset, book.total - inset, lead: .23);
  final hits = <StaffHit>[];

  StaffSystem build(List<WrittenLink> links) {
    final rows = <_Drawing>[];
    final first = group.first, last = group.last;
    final unit = book.unit;
    final topInset = first.startBar && first.measure != 0 ? 1.75 : .55;
    final (harmonies, start) = book.harmony.place(columns, grid, topInset);
    var (directions, endings, y) = placeDirections(
      book.score,
      group,
      grid,
      book.measure,
      book.name,
      start,
      book.selected,
      book.lyric,
    );
    for (final voice in book.voices) {
      final source = rowLyricSource(voice, book.voices.last, book.shared);
      final row = _Row(
        this,
        voice,
        source,
        links
            .where(
              (l) => l.voice == (l.kind == LinkKind.extension ? source : voice),
            )
            .toList(),
      );
      y = row.place(y) + 1.58;
      rows.add(row.drawing);
    }
    final top = rows.first;
    for (final label in directions) {
      top.text(
        label.text,
        label.center.dx,
        label.center.dy - top.y,
        label.width,
        label.style,
      );
    }
    if (first.startBar && first.measure != 0) {
      final number =
          book.score.measures[first.measure].number ?? '${first.measure + 1}';
      final w = math.min(3.0, book.measure(number, book.number).width);
      top.text(number, book.gutter + w / 2, .81 - top.y, w + .05, book.number);
    }
    if (rows.length > 1) {
      final x = book.gutter;
      final end = rows.last.y - top.y + 4;
      top.vertical(x, 0, end, .15);
      top.vertical(x - .88, -.14, end + .14, .45);
      top.mark(0xe003, x - 1.11, -.12);
      top.mark(0xe004, x - 1.11, end + .12);
      // The common grid leaves a gutter at each true barline. Connect only
      // complete bars, never a forced line break within a measure.
      for (final piece in group.skip(1)) {
        if (piece.startBar) {
          top.vertical(grid.starts[piece.measure]!, 0, end, .09);
        }
      }
      if (last.endBar) top.vertical(grid.right - .14, 0, end, .09);
    }
    return StaffSystem._(
      Size(book.width, (y + .65) * unit),
      first.measure,
      last.measure,
      columns.first.tick,
      columns.last.tick,
      unit,
      book.style,
      book.lyric,
      rows,
      List.unmodifiable(hits),
      endings,
      harmonies,
      PlaybackGrid(
        grid,
        columns,
        top: .2,
        bottom: y - 1,
        cursorWidth: 1.1,
        color: book.style.playhead,
        unit: unit,
      ),
    );
  }
}

class _Row {
  _Row(this.system, this.voice, this.lyricVoice, this.links);
  final _SystemBuilder system;
  final Voice voice;
  final Voice? lyricVoice;
  final List<WrittenLink> links;
  late final book = system.book;
  late final grid = system.grid;
  final drawing = _Drawing();
  late final lyrics = LyricRows(book.lyrics, grid);
  final chords = <_Chord>[];
  final byId = <String, _Chord>{};
  double high = -.6, low = 4.6;

  double place(double top) {
    _lines();
    for (final col in system.columns) {
      final change = col.clefs?[voice];
      if (change != null && col != system.columns.first) {
        _clef(change, grid.x[col.index]! - col.left + .2, .78);
      }
      // The shared voice may enter on a column with no bottom-staff note.
      final source = col.chords[lyricVoice];
      if (source != null) {
        lyrics.add(col, source.heads.map((h) => h.note));
      }
      final chord = col.chords[voice];
      if (chord == null) continue;
      chord.x = grid.x[col.index]!;
      chords.add(chord);
      for (final head in chord.heads) {
        byId[head.note.id] = chord;
      }
    }
    _stems();
    for (final chord in chords) {
      _details(chord);
    }
    _curves();
    for (final chord in chords) {
      final marks = chord.marks;
      if (marks == null) continue;
      final upper = chord.markTop, lower = chord.markBottom;
      marks.place(chord.x, upper, lower, chord.scale, drawing.mark);
      high = math.min(high, upper - marks.above * chord.scale);
      low = math.max(low, lower + marks.below * chord.scale);
    }
    for (final l in links.where((l) => l.kind == LinkKind.extension)) {
      lyrics.heights.putIfAbsent((
        l.line!,
        0,
      ), () => book.lyrics.word(l.start.note.lyrics[l.line]!.text).height);
    }
    final bottom = lyrics.place(
      book.score.lyricLines[lyricVoice] ?? const <String>{},
      low + .62,
      .23,
    );
    _extensions();
    drawing.y = top - high;
    _targets();
    return drawing.y + bottom;
  }

  void _lines() {
    final start = book.gutter;
    final first = system.group.first;
    final opening = book.signatures[first.measure][voice]!;
    final s = first.startBar
        ? opening.signature
        : _Signature(
            book.score.measures[first.measure].staffAt(
              voice,
              first.columns.first.tick,
            ),
          );
    // On subsequent fragments, only repeat the clef and current key.
    final prefix = first.startBar ? opening : _Prefix(s, s);
    final label = book.labels[voice];
    if (label != null) {
      final w = math.max(.5, start - 1.64);
      drawing.text(label, w / 2, 2, w, book.name);
    }
    for (var i = 0; i < 5; i++) {
      drawing.horizontal(start, grid.right, i.toDouble(), .105);
    }
    _clef(s, start + .53, 1);
    var x = start + 3.68;
    for (final step in prefix.cancelled) {
      drawing.mark(0xe261, x, 4 - step / 2);
      x += .91;
    }
    for (int i = 0; i < s.fifths.abs(); i++) {
      final sy = 4 - s.keyStep(i, s.fifths) / 2;
      drawing.mark(s.fifths < 0 ? 0xe260 : 0xe262, x, sy);
      high = math.min(high, sy - (s.fifths < 0 ? 1.76 : 1.4));
      low = math.max(low, sy + 1.4);
      x += s.fifths < 0 ? 1.02 : 1.13;
    }
    final meter = prefix.meter;
    if (meter != null) {
      void digits(int value, double y) {
        final codes = value.toString().codeUnits;
        var dx = x + .49 + (prefix.meterWidth - .65 - codes.length * 1.88) / 2;
        for (final digit in codes) {
          drawing.mark(0xe080 + digit - 48, dx, y);
          dx += 1.88;
        }
      }

      digits(meter.beats, 1);
      digits(meter.beatType, 3);
    }
    for (final line in systemBarlines(
      book.score,
      system.group,
      grid,
      rightInset: .14,
    )) {
      _barline(line);
    }
  }

  void _clef(_Signature s, double x, double scale) {
    final y = 5.0 - s.line;
    drawing.mark(s.glyph, x, y, scale);
    final (above, below) = switch (s.clef.sign) {
      'G' => (4.4, 2.64),
      'F' => (1.06, 2.55),
      _ => (2.04, 2.04),
    };
    high = math.min(high, y - above * scale);
    low = math.max(low, y + below * scale);
    if (s.clef.octaveChange != 0) {
      final upper = s.clef.octaveChange > 0;
      final pos = upper ? y - above * scale - .6 : y + below * scale + .6;
      drawing.text(
        s.clef.octaveChange.abs() == 1 ? '8' : '15',
        x + 1.35 * scale,
        pos,
        2.5,
        book.number,
      );
      high = math.min(high, pos - .75);
      low = math.max(low, pos + .75);
    }
  }

  void _barline(SystemBarline line) {
    final x = line.x;
    final forward = line.repeatStart, backward = line.repeatEnd;
    final finalBar = line.style == BarlineStyle.lightHeavy;
    drawing.vertical(x, 0, 4, backward || forward || finalBar ? .32 : .14);
    if (line.style == BarlineStyle.lightLight || finalBar || backward) {
      drawing.vertical(x - .56, 0, 4, .14);
    }
    if (forward) drawing.vertical(x + .56, 0, 4, .14);
    for (final side in [if (forward) 1, if (backward) -1]) {
      for (final y in [1.5, 2.5]) {
        drawing.mark(0xe1e7, x + side * 1.12 - .2, y);
      }
    }
  }

  void _targets() {
    final unit = book.unit;
    Rect rect(double x, double y, double w, double h) => Rect.fromCenter(
      center: Offset(x, drawing.y + y) * unit,
      width: w * unit,
      height: h * unit,
    );
    for (final c in chords) {
      for (final h in c.heads) {
        final rest = h.step == null;
        final symbol = (
          step: h.step,
          type: _types[h.type],
          dots: h.dots,
          accidental: h.accidental,
          stemUp: c.hasStem ? c.up : null,
          beamed: c.beamed,
        );
        system.hits.add(
          StaffHit._(
            rect(
              c.x + h.shift,
              h.y,
              h.width,
              rest
                  ? 2.1
                  : h.type == 0
                  ? 1.24
                  : c.scale,
            ),
            h.note,
            c.column.measure,
            c.column.tick,
            symbol: symbol,
          ),
        );
      }
    }
    for (final w in lyrics.words) {
      system.hits.add(
        StaffHit._(
          rect(w.x, lyrics.heights[w.lane]!, w.size.width, w.size.height),
          w.note,
          w.column.measure,
          w.column.tick,
          lyricLine: w.lane.$1,
          align: w.align,
        ),
      );
    }
  }

  void _details(_Chord c) {
    var upper = -.4, lower = 4.4;
    final ledgers = <int, (double, double)>{};
    for (final h in c.heads) {
      final x = c.x + h.shift;
      final step = h.step;
      if (step == null) {
        upper = math.min(upper, h.y - 1.55);
        lower = math.max(lower, h.y + math.max(1.5, (h.type - 1) / 2));
      } else {
        upper = math.min(upper, h.y - .6);
        lower = math.max(lower, h.y + .6);
        final sign = h.accidental;
        if (sign != null) {
          drawing.mark(_signGlyphs[sign + 2], c.x - h.signOffset, h.y, c.scale);
          upper = math.min(upper, h.y - 1.76);
          lower = math.max(lower, h.y + 1.4);
        }
        void ledger(int line) {
          final prev = ledgers[line];
          ledgers[line] = (
            math.min(prev?.$1 ?? x, x - h.width / 2 - .33),
            math.max(prev?.$2 ?? x, x + h.width / 2 + .33),
          );
        }

        for (var i = 10; i <= step; i += 2) {
          ledger(i);
        }
        for (var i = -2; i >= step; i -= 2) {
          ledger(i);
        }
      }
      for (var i = 0; i < h.dots; i++) {
        final y = step == null ? 1.5 : h.y - (step.isEven ? .5 : 0);
        drawing.mark(
          0xe1e7,
          x + h.width / 2 + (.33 + i * .59) * c.scale,
          y,
          c.scale,
        );
      }
    }
    high = math.min(high, upper);
    low = math.max(low, lower);
    if (c.marks != null) {
      if (c.hasStem) {
        final margin = .3 + (c.beamed ? 0 : math.max(0, c.flags - 2) * .8);
        upper = math.min(upper, c.stemY - margin);
        lower = math.max(lower, c.stemY + margin);
      }
      c.markTop = upper;
      c.markBottom = lower;
    }
    for (final e in ledgers.entries) {
      drawing.horizontal(e.value.$1, e.value.$2, 4 - e.key / 2, .16);
    }
  }

  void _stems() {
    for (final group in _groups(chords)) {
      final c = group.first;
      if (!c.hasStem) continue;
      final up = c.up;
      final side = up ? -1.0 : 1.0;
      final beamed = group.length > 1;
      final levels = group.map((n) => n.flags).reduce(math.max);
      for (final n in group) {
        n.beamed = beamed;
      }
      // Fit the beam to the outside notes, then shift the whole beam to
      // leave sufficient stem length for every interior note and beam level.
      final start = group.first.stemX;
      final span = group.last.stemX - start;
      double outer(_Chord n) => up ? n.high : n.low;
      final slope = beamed
          ? ((outer(group.last) - outer(c)) * .32).clamp(-.72, .72) / span
          : 0.0;
      final scale = c.scale;
      final length = (3.5 + math.max(0, levels - 2) * .69) * scale;
      var intercept = outer(c) + side * length;
      for (final n in group) {
        final y = outer(n) + side * length - slope * (n.stemX - start);
        intercept = up ? math.min(intercept, y) : math.max(intercept, y);
      }
      if (c.forced == null && !c.column.isGrace) {
        intercept = up ? math.min(2, intercept) : math.max(2, intercept);
      }
      double beamY(double x) => intercept + slope * (x - start);
      for (final n in group) {
        final x = n.stemX;
        final end = n.stemY = beamY(x);
        drawing.vertical(x, up ? n.low - .17 : n.high + .17, end, .12 * scale);
        if (n.marks?.stemTremolo case final code?) {
          drawing.mark(code, x, end - side * 1.4, scale);
        }
        if (n.details?.grace?.slash == true) {
          final y = end - side * 1.15;
          drawing.shapes.add(
            ScorePath()
              ..moveTo(x - .55, y + .36)
              ..lineTo(x + .62, y - .52)
              ..lineTo(x + .62, y - .38)
              ..lineTo(x - .55, y + .50)
              ..close(),
          );
        }
        high = math.min(high, end - .14);
        low = math.max(low, end + .14);
        if (!beamed && n.flags > 0) {
          drawing.mark(
            0xe240 + (n.flags - 1) * 2 + (up ? 0 : 1),
            x - .06 * scale,
            end,
            scale,
          );
          final extra = math.max(0, levels - 2) * .8;
          high = math.min(high, end - extra);
          low = math.max(low, end + extra);
        }
      }
      for (int k = 1; beamed && k <= levels; k++) {
        for (int a = 0; a < group.length; a++) {
          if (group[a].flags < k) continue;
          final first = group[a];
          var left = first.stemX - .06, right = first.stemX + .06;
          while (a + 1 < group.length && _join(group[a], group[a + 1], k)) {
            right = group[++a].stemX + .06;
          }
          if (right - left < .2) {
            final hook = first.beam(k);
            final back =
                hook == 'backward hook' || (hook != 'forward hook' && a > 0);
            if (back) {
              left -= 1.1;
            } else {
              right += 1.1;
            }
          }
          final y1 = beamY(left) - side * (k - 1) * .77 * scale;
          final y2 = beamY(right) - side * (k - 1) * .77 * scale;
          drawing.shapes.add(
            ScorePath()
              ..moveTo(left, y1)
              ..lineTo(right, y2)
              ..lineTo(right, y2 - side * .49 * scale)
              ..lineTo(left, y1 - side * .49 * scale)
              ..close(),
          );
        }
      }
    }
  }

  void _curves() {
    final curves = links.where((l) => l.kind != LinkKind.extension).toList()
      ..sort((a, b) => (a.to - a.from).compareTo(b.to - b.from));
    final placed =
        <({double left, double right, double edge, bool above, bool tie})>[];
    for (final l in curves) {
      final a = byId[l.start.note.id], b = byId[l.end.note.id];
      final tie = l.kind == LinkKind.tie;
      final count = l.kind == LinkKind.tuplet ? l.count : null;
      final segment = chords
          .where((n) => n.column.index >= l.from && n.column.index <= l.to)
          .toList();
      if (segment.isEmpty) continue;
      final first = segment.first, last = segment.last;
      // The curve must stay on the same side when split by a line break.
      final from = book.endpoints[l.start.note.id]!;
      final to = book.endpoints[l.end.note.id]!;
      final source = from.chord, target = to.chord;
      final reference = source.heads.length > 1 ? from : to;
      final chordTie = tie && reference.chord.heads.length > 1;
      final above = chordTie
          ? reference.head.y < (reference.chord.high + reference.chord.low) / 2
          : count != null || !source.up || !target.up;
      final sign = above ? -1.0 : 1.0;
      double edge(_Chord chord) {
        // A tie belongs to one pitch, even when the other chord tones change.
        if (chordTie && (chord == a || chord == b)) {
          return (chord == a ? from.head.y : to.head.y) + sign * .55;
        }
        var y = above ? chord.high : chord.low;
        if (chord.hasStem && chord.up == above && !tie) y = chord.stemY;
        // Reserve space for an accidental just to the left of the last head.
        if (chord == last && b != null && !tie) {
          for (final h in chord.heads.where((h) => h.accidental != null)) {
            y = above ? math.min(y, h.y - 1.05) : math.max(y, h.y + .65);
          }
        }
        return y + sign * .82;
      }

      final x1 = a == null
          ? system.inset + .05
          : a.x + (tie ? from.head.shift + from.head.width / 2 + .14 : .24);
      final x2 = b == null
          ? grid.right - .13
          : b.x - (tie ? to.head.width / 2 + .14 - to.head.shift : .24);
      final length = x2 - x1;
      if (length < .22) continue;
      var start = edge(first), end = edge(last);
      final slope = math.min(1.55, length * .24);
      if ((start - end).abs() > slope) {
        final outside = above ? math.min(start, end) : math.max(start, end);
        if (start != outside) start = outside - sign * slope;
        if (end != outside) end = outside - sign * slope;
      }
      if (a == null) start += sign * .67;
      if (b == null) end += sign * .67;
      final limit = tie && source.up == target.up ? 1.05 : 2.0;
      var arch = math.min(limit, math.max(.68, length * .2));
      for (final n in segment) {
        if (n == first || n == last) continue;
        final t = (n.x - x1) / length;
        if (t <= .02 || t >= .98) continue;
        final needed = (edge(n) - (start + (end - start) * t)) * sign;
        arch = math.max(arch, needed / (3 * t * (1 - t)));
      }
      // Move the endpoints for wide leaps instead of drawing a tall loop.
      if (arch > 3.2) {
        final extreme = segment.map(edge).reduce(above ? math.min : math.max);
        start = extreme;
        end = extreme;
        arch = 1.6;
      }
      for (final other in placed) {
        if (chordTie && other.tie) continue;
        if (other.above == above && x1 < other.right && x2 > other.left) {
          start = above
              ? math.min(start, other.edge - .28)
              : math.max(start, other.edge + .28);
          end = above
              ? math.min(end, other.edge - .28)
              : math.max(end, other.edge + .28);
        }
      }
      final extreme =
          (above ? math.min(start, end) : math.max(start, end)) +
          sign * (arch * .75 + .22);
      placed.add((left: x1, right: x2, edge: extreme, above: above, tie: tie));
      high = math.min(high, extreme);
      low = math.max(low, extreme);
      if (count != null) {
        drawing.text(count, (x1 + x2) / 2, extreme - .64, 3, book.number);
        high = math.min(high, extreme - 1.5);
      }
      // Only lift a mark for curves crossing its chord, not a distant
      // tuplet or high note elsewhere in the system.
      for (final chord in segment) {
        if (chord.marks == null) continue;
        if (above) {
          chord.markTop = math.min(
            chord.markTop,
            extreme - (count == null ? 0 : 1.5),
          );
        } else {
          chord.markBottom = math.max(chord.markBottom, extreme);
        }
      }
      final u = x1 + length * .31, v = x2 - length * .31;
      final h = arch * sign;
      drawing.shapes.add(
        ScorePath()
          ..moveTo(x1, start)
          ..cubicTo(u, start + h, v, end + h, x2, end)
          ..cubicTo(
            v,
            end + h - sign * .21,
            u,
            start + h - sign * .21,
            x1,
            start,
          )
          ..close(),
      );
    }
  }

  void _extensions() {
    late final rightEdges = {
      for (final w in lyrics.words)
        (w.note.id, w.lane.$1): w.x + w.size.width / 2,
    };
    for (final link in links) {
      if (link.kind != LinkKind.extension) continue;
      final end = grid.x[link.to] ?? grid.right - .6;
      final start = rightEdges[(link.start.note.id, link.line)];
      final text = link.start.note.lyrics[link.line]!.text;
      final y = lyrics.heights[(link.line!, 0)];
      if (text.isEmpty || y == null) continue;
      final x = start == null ? system.inset : start + .29;
      if (end > x + .2) drawing.horizontal(x, end + .4, y + .7, .085);
    }
  }
}
