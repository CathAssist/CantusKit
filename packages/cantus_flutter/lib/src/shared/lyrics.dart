import 'dart:math' as math;

import 'package:cantus_core/cantus_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'layout.dart';
import 'links.dart';

/// How written lyrics are assigned to a group of staves.
enum JianpuLyricMode {
  /// Share matching verses and onsets, or follow an explicitly selected voice.
  automatic,

  /// Follow one visible singing voice, even if the other voices differ.
  shared,

  /// Keep each voice's lyrics below its own notes.
  perVoice,
}

Voice? sharedLyricSource(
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
    late final graces = GraceOrder();
    final reference =
        <
          (int, int?, String),
          ({Lyric lyric, Set<int>? passes, Set<Voice> seen})
        >{};
    for (final n in bar.notes) {
      if (!singing.contains(n.voice)) continue;
      if (n.lyrics.isEmpty && n.length != 0) continue;
      final notation = score.notation[n.id];
      // Untexted graces also advance the column of the next syllable.
      final grace = notation?.grace == null ? null : graces.add(n, notation!);
      for (final row in n.lyrics.entries) {
        final key = (n.start, grace, row.key);
        final word = row.value;
        final passes = notation?.passes;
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

/// A shared source is displayed only below the last visible staff.
Voice? rowLyricSource(Voice voice, Voice last, Voice? shared) {
  if (shared == null) return voice;
  return voice == last ? shared : null;
}

typedef LyricLane = (String, int);

class _Recitation {
  _Recitation(this.note, this.width);
  final ScoreNote note;
  final double width;
  ScoreColumn? next;

  double rightEdge(SystemGrid grid, int measure) {
    if (next case final column?) {
      final x = grid.x[column.index];
      if (x != null) return x - column.left;
    }
    // A long measure may have wrapped before the release.
    return grid.starts[measure + 1] ?? grid.right;
  }
}

/// A reciting tone can carry a whole phrase. The first character sits under
/// the attack, and the rest can use the duration up to the next onset.
class LyricSpacing {
  LyricSpacing(this.score, this.measure, this.style, this.limit);
  final Score score;
  final _recitations = <ScoreColumn, Map<String, _Recitation>>{};
  final ScoreTextMetrics measure;
  final TextStyle style;
  final double limit;
  late final _em = style.fontSize! / measure.unit;
  late final _gap = .4 * _em;

  Size word(String text) => measure(text, style, limit);

  double halfWidth(ScoreColumn column, ScoreNote note) {
    final sustained =
        note.length >= 2 * score.ticksPerQuarter &&
        score.measures[column.measure].staffFor(note.voice).freeTime;
    double width = 0;
    for (final line in note.lyrics.values) {
      if (line.text.isEmpty) continue;
      final size = sustained ? measure(line.text, style) : word(line.text);
      width = math.max(width, size.width);
    }
    // Keep short syllables, including a trailing punctuation mark, centred.
    if (sustained && width > 2 * _em + .01) {
      (_recitations[column] ??= {})[note.id] = _Recitation(note, width);
      return _em / 2;
    }
    return width / 2;
  }

  /// Share the space already reserved for dashes, other voices and symbols.
  /// Spread any shortfall across the held columns, keeping room for the
  /// cadence. Simultaneous phrases use the same space. Prefer breaks at the
  /// start of a phrase or after its final extended note.
  void reserve(
    List<ScoreColumn> columns,
    double available,
    WrittenLinks links,
    Set<int> breaks,
  ) {
    if (_recitations.isEmpty) return;
    final extra = <ScoreColumn, ({double min, double ideal})>{};
    var heldUntil = 0;
    for (final (i, col) in columns.indexed) {
      available -= col.minimum;
      // A tie or a release in another voice can fall inside this phrase.
      if (col.tick < heldUntil) breaks.remove(col.tick);
      final phrases = _recitations[col];
      if (phrases == null) continue;
      if (col.tick >= heldUntil) breaks.add(col.tick);
      for (final phrase in phrases.values) {
        final release = phrase.note.start + phrase.note.length;
        final extension = links.sharedExtensionEnd(phrase.note);
        final last = extension?.note ?? phrase.note;
        heldUntil = math.max(heldUntil, last.start + last.length);
        breaks.add(heldUntil);
        var span = _em / 2 + col.right - _gap;
        var end = i + 1;
        while (end < columns.length &&
            (columns[end].tick < release ||
                extension != null && columns[end].index < extension.index)) {
          span += columns[end++].minimum;
        }
        if (end < columns.length) phrase.next = columns[end];
        final minimum = math.min(limit, phrase.width);
        if (span >= phrase.width) continue;
        final min = (minimum - span) / (end - i);
        final ideal = (phrase.width - span) / (end - i);
        for (var j = i; j < end; j++) {
          final c = columns[j];
          final prior = extra[c];
          extra[c] = (
            min: math.max(min, prior?.min ?? 0),
            ideal: math.max(ideal, prior?.ideal ?? 0),
          );
        }
      }
    }
    if (extra.isEmpty) return;
    double min = 0, ideal = 0;
    for (final gap in extra.values) {
      min += gap.min;
      ideal += gap.ideal;
    }
    final fit = ideal <= min
        ? 1.0
        : ((available - min) / (ideal - min)).clamp(0.0, 1.0);
    for (final entry in extra.entries) {
      final gap = entry.value;
      entry.key.right += gap.min + (gap.ideal - gap.min) * fit;
    }
  }

  static final _punctuation = RegExp(r'\p{Po}', unicode: true);

  Size _phrase(String text, double width) {
    final full = measure(text, style);
    if (full.width <= width + .001) return full;
    final wrapped = measure(text, style, width);
    // Balance the lines without adding another line or editing the text.
    final lines = (wrapped.height / full.height).round();
    if (lines <= 1) return wrapped;
    var balanced = full.width / lines + _em;
    // For two lines prefer a nearby phrase break if both halves still fit.
    if (lines == 2) {
      for (final mark in _punctuation.allMatches(text)) {
        final prefix = measure(text.substring(0, mark.end), style).width;
        if (prefix < full.width / 2) continue;
        if (prefix <= full.width * 2 / 3 + .001) balanced = prefix;
        break;
      }
    }
    if (balanced >= width) return wrapped;
    final size = measure(text, style, balanced);
    return size.height <= wrapped.height ? size : wrapped;
  }
}

typedef LyricWord = ({
  ScoreNote note,
  ScoreColumn column,
  LyricLane lane,
  Size size,
  double x,
  TextAlign align,
});

/// Verse rows follow source order. Chord tones at the same tick may have
/// different words for the same verse, so they need separate lanes.
class LyricRows {
  LyricRows(this.spacing, this.grid);
  final LyricSpacing spacing;
  final SystemGrid grid;
  final heights = <LyricLane, double>{};
  final words = <LyricWord>[];

  void add(ScoreColumn column, Iterable<ScoreNote> notes) {
    final counts = <String, int>{};
    for (final n in notes) {
      if (n.start != column.tick || n.lyrics.isEmpty) continue;
      final x = grid.x[column.index]!;
      final phrase = spacing._recitations[column]?[n.id];
      final left = x - spacing._em / 2;
      final right = phrase?.rightEdge(grid, column.measure);
      for (final l in n.lyrics.entries) {
        if (l.value.text.isEmpty) continue;
        final size = right == null
            ? spacing.word(l.value.text)
            : spacing._phrase(
                l.value.text,
                math.max(spacing._em, right - left - spacing._gap),
              );
        final index = counts[l.key] ?? 0;
        counts[l.key] = index + 1;
        final lane = (l.key, index);
        heights[lane] = math.max(heights[lane] ?? 0, size.height);
        words.add((
          note: n,
          column: column,
          lane: lane,
          size: size,
          x: phrase == null ? x : left + size.width / 2,
          align: phrase == null ? TextAlign.center : TextAlign.left,
        ));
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
