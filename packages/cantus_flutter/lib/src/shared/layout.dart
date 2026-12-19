import 'dart:math' as math;

import 'package:cantus_core/cantus_core.dart';
import 'package:flutter/widgets.dart';

import 'canvas.dart';

List<Voice> visibleVoices(Score score, Set<Voice>? selection) {
  final visible = score.voices
      .where((v) => selection == null || selection.contains(v))
      .toList();
  if (selection != null && visible.length != selection.length) {
    throw ArgumentError('Unknown voice');
  }
  return List.unmodifiable(visible);
}

String voiceName(Score score, List<Voice> voices, Voice v) {
  final part = score.parts[v.part];
  var name = part?.abbreviation ?? part?.name ?? v.part;
  if (voices.any((a) => a != v && a.part == v.part)) {
    final multi = voices.any((a) => a.part == v.part && a.staff != v.staff);
    name += multi ? ' ${v.staff}.${v.voice}' : ' ${v.voice}';
  }
  return name;
}

/// Column widths are expressed in the caller's units (pixels or staff spaces).
abstract class ScoreColumn {
  ScoreColumn(this.measure, this.tick);
  final int measure;
  final int tick;
  bool isGrace = false;
  late int index;
  late double left, right, weight;
  double get minimum => left + right;
}

/// Count grace attacks within a written tick. Chord tones share an attack.
class GraceOrder {
  final _next = <(Voice, int), int>{};

  int add(ScoreNote note, NoteNotation notation) {
    final key = (note.voice, note.start);
    var n = _next[key] ?? 0;
    if (notation.chordRootId != null && n > 0) n--;
    _next[key] = n + 1;
    return n;
  }
}

/// Grace attacks occupy separate, closely spaced columns before the ordinary
/// onset. Their written tick stays unchanged for harmony, lyrics and seeking.
class GraceColumns<C extends ScoreColumn> {
  GraceColumns(this.create);
  final C Function(int, int) create;
  final _at = <int, List<C>>{};
  final _order = GraceOrder();

  C add(int measure, ScoreNote note, NoteNotation notation) {
    final n = _order.add(note, notation);
    final columns = _at[note.start] ??= [];
    if (columns.length == n) {
      columns.add(create(measure, note.start)..isGrace = true);
    }
    return columns[n];
  }

  List<C> merge(List<C> ordinary) {
    if (_at.isEmpty) return ordinary;
    final ticks = _at.keys.toList()..sort();
    final result = <C>[];
    var i = 0;
    for (final col in ordinary) {
      while (i < ticks.length && ticks[i] <= col.tick) {
        result.addAll(_at[ticks[i++]]!);
      }
      result.add(col);
    }
    while (i < ticks.length) {
      result.addAll(_at[ticks[i++]]!);
    }
    return result;
  }
}

class BarPiece<C extends ScoreColumn> {
  BarPiece(
    this.columns,
    this.startBar,
    this.endBar,
    this.prefix,
    this.pad,
    double naturalUnit,
  ) {
    var min = prefix + 2 * pad;
    var ideal = min;
    for (final col in columns) {
      min += col.minimum;
      ideal += math.max(col.minimum, col.weight * naturalUnit);
    }
    minimum = min;
    preferred = ideal;
  }
  final List<C> columns;
  final bool startBar, endBar;
  final double prefix, pad;
  late final double minimum, preferred;
  int get measure => columns.first.measure;
}

/// Keep a whole measure whenever possible. Inside a long measure, break at
/// a common beat group first. Never invent a barline at a forced wrap.
Iterable<BarPiece<C>> splitBar<C extends ScoreColumn>(
  List<C> columns, {
  required double width,
  required double pad,
  required double naturalUnit,
  required bool Function(int) isBeat,
  double prefix = 0,
  double? continuationWidth,
}) sync* {
  var start = 0;
  while (start < columns.length) {
    var inset = start == 0 ? prefix : 0.0;
    final available = start == 0 ? width : continuationWidth ?? width;
    var budget = available - inset - 2 * pad;
    int end = start, beat = start;
    while (end < columns.length && columns[end].minimum <= budget + .001) {
      budget -= columns[end].minimum;
      end++;
      if (end < columns.length &&
          columns[end - 1].tick != columns[end].tick &&
          isBeat(columns[end].tick)) {
        beat = end;
      }
    }
    // Keep a grace group with its main attack whenever it fits on a line.
    if (end < columns.length &&
        end > start &&
        columns[end - 1].isGrace &&
        columns[end - 1].tick == columns[end].tick) {
      var earlier = end;
      while (earlier > start &&
          columns[earlier - 1].tick == columns[end].tick) {
        earlier--;
      }
      if (earlier > start) end = earlier;
    }
    if (end == start) {
      inset = math.max(0, available - 2 * pad - columns[start].minimum);
      end++;
    } else if (end != columns.length && beat > start) {
      end = beat;
    }
    yield BarPiece(
      columns.sublist(start, end),
      start == 0,
      end == columns.length,
      inset,
      pad,
      naturalUnit,
    );
    start = end;
  }
}

/// Minimize crowding and uneven lines, reserving the actual leading
/// signatures for each possible line break.
List<int> systemBreaks<C extends ScoreColumn>(
  List<BarPiece<C>> pieces,
  double width, {
  double Function(BarPiece<C>)? inset,
  bool Function(BarPiece<C>)? newLine,
}) {
  final n = pieces.length;
  final next = List.filled(n, n);
  final cost = List.filled(n + 1, double.infinity)..last = 0;
  for (int i = n - 1; i >= 0; i--) {
    final space = width - (inset?.call(pieces[i]) ?? 0);
    double used = 0, natural = 0;
    for (int j = i; j < n; j++) {
      used += pieces[j].minimum;
      if (j > i &&
          (used > space + .001 || (newLine?.call(pieces[j]) ?? false))) {
        break;
      }
      natural += pieces[j].preferred;
      final delta = (natural - space) / space;
      final value =
          cost[j + 1] + delta * delta * (delta > 0 ? 1.25 : 1.0) + .15;
      if (value < cost[i]) {
        next[i] = j + 1;
        cost[i] = value;
      }
    }
  }
  return next;
}

/// Share the same horizontal grid across all voices. A longer duration
/// receives more of the space left after allocating glyph and lyric widths.
class SystemGrid {
  final x = <int, double>{};
  final starts = <int, double>{};
  late final double right;
  SystemGrid(
    List<BarPiece> group,
    double start,
    double width, {
    double lead = .5,
  }) {
    final minimum = group.fold<double>(0, (sum, p) => sum + p.minimum);
    final weight = group
        .expand((p) => p.columns)
        .fold<double>(0, (sum, c) => sum + c.weight);
    final extra = weight == 0 ? 0.0 : math.max(0.0, width - minimum) / weight;
    var cursor = start;
    for (final p in group) {
      starts[p.measure] = cursor;
      cursor += p.pad + p.prefix;
      for (final c in p.columns) {
        final slack = extra * c.weight;
        x[c.index] = cursor + c.left + slack * lead;
        cursor += c.minimum + slack;
      }
      cursor += p.pad;
    }
    right = cursor;
  }
}

typedef SystemBarline = ({
  double x,
  BarlineStyle style,
  bool repeatStart,
  bool repeatEnd,
});

/// A wrapped boundary closes the previous system. Only a forward repeat
/// (or the plain opening rule in numbered notation) starts the next one.
Iterable<SystemBarline> systemBarlines(
  Score score,
  List<BarPiece> group,
  SystemGrid grid, {
  bool drawOpening = false,
  double rightInset = 0,
}) sync* {
  SystemBarline boundary(
    int i,
    double x, {
    bool first = false,
    bool last = false,
  }) {
    final forward = !last && score.repeats.any((r) => r.start == i);
    final backward = !first && score.repeats.any((r) => r.end == i);
    var style = BarlineStyle.regular;
    if (!first && !forward && !backward) {
      final end =
          last && (i == score.measures.length || i - 1 == score.daCapoFine);
      style =
          score.measures[i - 1].rightBarline ??
          (end ? BarlineStyle.lightHeavy : BarlineStyle.regular);
    }
    return (x: x, style: style, repeatStart: forward, repeatEnd: backward);
  }

  for (final piece in group) {
    if (!piece.startBar) continue;
    final first = piece == group.first;
    final line = boundary(
      piece.measure,
      grid.starts[piece.measure]!,
      first: first,
    );
    if (!first || drawOpening || line.repeatStart) yield line;
  }
  if (group.last.endBar) {
    yield boundary(group.last.measure + 1, grid.right - rightInset, last: true);
  }
}

typedef ScoreLabel = ({
  String text,
  Offset center,
  double width,
  TextStyle style,
});

/// One system-local segment in logical pixels. Only true endpoints
/// carry a number or hook, even when a single bar wraps.
typedef EndingBracket = ({Rect rect, bool start, bool stop, Color color});

void paintEndings(ScoreCanvas canvas, List<EndingBracket> endings) {
  for (final ending in endings) {
    final r = ending.rect;
    final pen = Paint()
      ..color = ending.color
      ..strokeWidth = r.height * .06;
    canvas.drawLine(r.topLeft, r.topRight, pen);
    if (ending.start) canvas.drawLine(r.topLeft, r.bottomLeft, pen);
    if (ending.stop) canvas.drawLine(r.topRight, r.bottomRight, pen);
  }
}

/// One row of directions shared by all visible voices. A split bar owns
/// its opening direction on the first piece and its jump on the last.
(List<ScoreLabel>, List<EndingBracket>, double) placeDirections(
  Score score,
  List<BarPiece> pieces,
  SystemGrid grid,
  ScoreTextMetrics measure,
  TextStyle style,
  double top,
  Set<Voice> voices,
  TextStyle wordsStyle, {
  bool headingShowsTempo = true,
}) {
  final labels = <ScoreLabel>[];
  final left = grid.starts[pieces.first.measure]!;
  final span = grid.right - left;
  var bottom = top;
  var previousRight = left;
  void add(
    String text,
    double anchor, {
    bool alignRight = false,
    bool words = false,
  }) {
    var font = words
        ? wordsStyle.copyWith(fontSize: style.fontSize, color: style.color)
        : style.copyWith(fontStyle: FontStyle.italic);
    var size = measure(text, font);
    if (size.width > span) {
      font = font.copyWith(fontSize: font.fontSize! * span / size.width);
      size = measure(text, font);
    }
    final width = math.min(span, size.width + 1 / measure.unit);
    final x = (alignRight ? anchor - width : anchor)
        .clamp(left, math.max(left, grid.right - width))
        .toDouble();
    if (x < previousRight) top = bottom;
    labels.add((
      text: text,
      center: Offset(x + width / 2, top + size.height / 2),
      width: width,
      style: font,
    ));
    previousRight = x + width + size.height * .4;
    bottom = math.max(bottom, top + size.height * 1.25);
  }

  for (final piece in pieces) {
    final i = piece.measure;
    if (piece.startBar &&
        score.measures[i].freeTime &&
        (i == 0 || !score.measures[i - 1].freeTime)) {
      add('Senza misura', grid.starts[i]!);
    }
    final route = score.jumpRoute;
    String? opening, closing;
    if (route != null) {
      if (i == route.segno) opening = 'Segno';
      if (i == route.coda) opening = 'Coda';
      if (i == route.until) closing = route.coda == null ? 'Fine' : 'To Coda';
      if (i == route.jump) {
        final back = route.segno == null ? 'D.C.' : 'D.S.';
        closing = '$back al ${route.coda == null ? "Fine" : "Coda"}';
      }
    }
    if (piece.startBar && opening != null) add(opening, grid.starts[i]!);
    final bar = score.measures[i];
    if (bar.words.isNotEmpty) {
      final anchors = <int, double>{
        for (final c in piece.columns)
          if (!c.isGrace) c.tick: grid.x[c.index]!,
        if (piece.endBar) bar.length: grid.starts[i + 1] ?? grid.right,
      };
      final seen = <(int, String)>{};
      for (final w in bar.wordsFor(voices)) {
        if (w.text == opening || w.text == closing) continue;
        // The header already prints the initial quarter-note tempo.
        if (headingShowsTempo &&
            i == 0 &&
            w.tick == 0 &&
            w.text == '♩ = ${bar.tempo.toStringAsFixed(0)}' &&
            bar.tempo % 1 == 0) {
          continue;
        }
        final x = anchors[w.tick];
        if (x != null && seen.add((w.tick, w.text))) {
          add(w.text, x, alignRight: w.tick == bar.length, words: true);
        }
      }
    }
    if (piece.endBar && closing != null) {
      add(closing, grid.starts[i + 1] ?? grid.right, alignRight: true);
    }
    if (!piece.endBar || score.daCapoFine == null) continue;
    if (i == score.daCapoFine || i == score.measures.length - 1) {
      add(
        i == score.daCapoFine ? 'Fine' : 'D.C.',
        grid.starts[i + 1] ?? grid.right,
        alignRight: true,
      );
    }
  }
  final endings = <EndingBracket>[];
  final unit = measure.unit;
  if (score.repeats.isEmpty) return (labels, endings, bottom);
  final h = measure('1.', style).height;
  final y = bottom + .1 * h;
  void bracket(int from, int end, String number) {
    if (from > pieces.last.measure || end <= pieces.first.measure) return;
    if (score.measures[from].hideEnding) return;
    final starts =
        from > pieces.first.measure ||
        from == pieces.first.measure && pieces.first.startBar;
    final ends =
        end <= pieces.last.measure ||
        end == pieces.last.measure + 1 && pieces.last.endBar;
    final x = grid.starts[from] ?? left;
    final right = grid.starts[end] ?? grid.right;
    final rect = Rect.fromLTRB(
      x * unit,
      y * unit,
      right * unit,
      (y + h * 1.15) * unit,
    );
    endings.add((
      rect: rect,
      start: starts,
      stop: ends && !score.measures[end - 1].endingDiscontinued,
      color: style.color!,
    ));
    if (starts) {
      final w = measure(number, style).width + 1 / unit;
      final scale = math.min(1.0, (right - x) / (w + h * .4));
      labels.add((
        text: number,
        center: Offset(x + (w / 2 + h * .2) * scale, y + h * .68),
        width: w * scale,
        style: style.copyWith(fontSize: style.fontSize! * scale),
      ));
    }
  }

  for (final r in score.repeats) {
    if (r.start > pieces.last.measure) break;
    if (r.firstEnding case final first?) {
      bracket(first, r.end, '1.');
      bracket(r.end, r.secondEndingEnd!, '2.');
    }
  }
  return (labels, endings, endings.isEmpty ? bottom : y + h * 1.35);
}

typedef LyricLane = (String, int);

/// Verse rows follow source order. Chord tones at the same tick may have
/// different words for the same verse, so they need separate lanes.
class LyricRows {
  final heights = <LyricLane, double>{};
  final words =
      <({ScoreNote note, ScoreColumn column, LyricLane lane, Size size})>[];
  void add(
    ScoreColumn column,
    Iterable<ScoreNote> notes,
    Size Function(String) measure,
  ) {
    final counts = <String, int>{};
    for (final n in notes) {
      if (n.start != column.tick) continue;
      for (final l in n.lyrics.entries) {
        if (l.value.text.isEmpty) continue;
        final size = measure(l.value.text);
        final index = counts[l.key] ?? 0;
        counts[l.key] = index + 1;
        final lane = (l.key, index);
        heights[lane] = math.max(heights[lane] ?? 0, size.height);
        words.add((note: n, column: column, lane: lane, size: size));
      }
    }
  }

  double place(Iterable<String> lines, double start, double gap) {
    var end = start;
    for (final line in lines) {
      for (var index = 0; ; index++) {
        final lane = (line, index);
        final h = heights[lane];
        if (h == null) break;
        heights[lane] = end + h / 2;
        end += h + gap;
      }
    }
    return end;
  }
}

int groupAt(int tick, int ppq, TimeSignature? time) {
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

/// Cache measurements for one reflow, in pixels or staff spaces.
class ScoreTextMetrics {
  ScoreTextMetrics([this.unit = 1]);
  final double unit;
  final _sizes = <(String, TextStyle, double), Size>{};

  Size call(String text, TextStyle style, [double limit = double.infinity]) =>
      _sizes.putIfAbsent((text, style, limit), () {
        final painter = scoreTextPainter(text, style, limit * unit);
        final size = painter.size / unit;
        painter.dispose();
        return size;
      });
}

TextPainter scoreTextPainter(
  String value,
  TextStyle style,
  double width, {
  bool ellipsis = false,
}) => TextPainter(
  text: TextSpan(text: value, style: style),
  textDirection: TextDirection.ltr,
  textAlign: TextAlign.center,
  maxLines: ellipsis ? 1 : null,
  ellipsis: ellipsis ? '…' : null,
)..layout(maxWidth: width);

void paintScoreText(
  ScoreCanvas canvas,
  Offset center,
  String text,
  TextStyle style,
  double width, {
  bool ellipsis = false,
}) {
  final painter = scoreTextPainter(text, style, width, ellipsis: ellipsis);
  canvas.drawText(painter, center - painter.size.center(Offset.zero));
  painter.dispose();
}
