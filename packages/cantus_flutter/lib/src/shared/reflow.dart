import 'dart:collection';

import 'package:cantus_core/cantus_core.dart';
import 'package:flutter/foundation.dart';

import 'layout.dart';
import 'links.dart';
import 'system.dart';

// Only reuse geometry for measures that can be engraved independently.
// A tie, slur, tuplet or lyric extension needs the full endpoint pass.
final _patterns = Expando<List<int>>();
final _jianpuPatterns = Expando<List<int>>();

List<int>? measurePatterns(Score score, {bool numbered = false}) {
  if (score.measures.length < 8 ||
      score.repeats.isNotEmpty ||
      score.jumpRoute != null ||
      score.daCapoFine != null) {
    return null;
  }
  final cache = numbered ? _jianpuPatterns : _patterns;
  final pattern = cache[score] ??= _match(score, numbered);
  return pattern.isEmpty ? null : pattern;
}

List<int> _match(Score score, bool numbered) {
  final bars = score.measures;
  final seen = <_MeasureKey, int>{};
  final contexts = <(int, int), int>{};
  final result = <int>[];
  var previous = -1;
  for (var i = 0; i < bars.length; i++) {
    final bar = bars[i];
    if (bar.words.isNotEmpty ||
        bar.hasGraceNotes ||
        bar.clefChanges.isNotEmpty ||
        bar.freeTime) {
      return const [];
    }
    var hash = Object.hash(
      bar.length,
      bar.rightBarline,
      bar.notes.length,
      Object.hashAll(bar.harmonies),
    );
    for (final note in bar.notes) {
      final d = score.notation[note.id];
      if (d != null &&
          (d.slurs.isNotEmpty ||
              d.ties.isNotEmpty ||
              d.tied.isNotEmpty ||
              d.tuplets.isNotEmpty)) {
        return const [];
      }
      hash = Object.hash(
        hash,
        note.start,
        note.length,
        note.pitch,
        numbered ? d?.jianpuOctave : null,
      );
      for (final word in note.lyrics.values) {
        if (word.extend != null) return const [];
        hash = Object.hash(hash, word.text);
      }
    }
    final current = seen.putIfAbsent(
      _MeasureKey(score, bar, numbered, hash),
      () => i,
    );
    // Courtesy accidentals, cancelled keys and signatures also depend on
    // the previous measure. Keep the final barline unique.
    final key = (previous, current);
    result.add(i == bars.length - 1 ? i : contexts.putIfAbsent(key, () => i));
    previous = current;
  }
  // A few isolated repeats do not justify retaining an engraving context.
  return contexts.length * 2 > bars.length ? const [] : result;
}

class _MeasureKey {
  _MeasureKey(this.score, this.bar, this.numbered, this.hashCode);
  final Score score;
  final Measure bar;
  final bool numbered;

  // Omit source IDs and measure numbers. These are bound only after wrapping.
  @override
  final int hashCode;

  @override
  bool operator ==(Object other) {
    if (other is! _MeasureKey) return false;
    final b = other.bar;
    if (numbered != other.numbered ||
        bar.length != b.length ||
        bar.rightBarline != b.rightBarline ||
        bar.notes.length != b.notes.length ||
        bar.staves.length != b.staves.length ||
        !listEquals(bar.harmonies, b.harmonies)) {
      return false;
    }
    for (final key in bar.staves.keys) {
      final a = bar.staves[key]!, z = b.staves[key];
      if (z == null ||
          a.key != z.key ||
          a.clef != z.clef ||
          a.transpose != z.transpose ||
          a.time?.beats != z.time?.beats ||
          a.time?.beatType != z.time?.beatType ||
          !listEquals(a.time?.groups, z.time?.groups)) {
        return false;
      }
    }
    for (var i = 0; i < bar.notes.length; i++) {
      final a = bar.notes[i], z = b.notes[i];
      if (a.voice != z.voice ||
          a.start != z.start ||
          a.length != z.length ||
          a.pitch != z.pitch ||
          !mapEquals(a.lyrics, z.lyrics) ||
          a.lyrics.length > 1 &&
              !listEquals(a.lyrics.keys.toList(), z.lyrics.keys.toList())) {
        return false;
      }
      final x = score.notation[a.id], y = score.notation[z.id];
      if (x?.type != y?.type ||
          x?.dots != y?.dots ||
          numbered && x?.jianpuOctave != y?.jianpuOctave ||
          x?.accidental != y?.accidental ||
          x?.stem != y?.stem ||
          x?.timeModification != y?.timeModification ||
          !listEquals(x?.marks, y?.marks) ||
          !listEquals(x?.beams, y?.beams)) {
        return false;
      }
    }
    return true;
  }
}

typedef RowMetrics = ({double height, int first, int last, int tick, int end});

RowMetrics _metrics(ScoreSystem row, [int shift = 0]) => (
  height: row.size.height,
  first: row.firstMeasure + shift,
  last: row.lastMeasure + shift,
  tick: row.firstTick,
  end: row.lastTick,
);

class _Row<S extends ScoreSystem> {
  _Row(this.metrics, this._build);
  final RowMetrics metrics;
  S Function()? _build;
  late final S value = _materialize();
  S _materialize() {
    final row = _build!();
    _build = null;
    return row;
  }
}

class _Systems<S extends ScoreSystem> extends UnmodifiableListView<S> {
  _Systems(this.rows) : super(rows.map((r) => r.value));
  final List<_Row<S>> rows;
}

/// Exact cumulative heights for jumps and reflow anchors. Do not force
/// deferred engraving just to find an off-screen measure.
class SystemIndex<S extends ScoreSystem> {
  SystemIndex(this.systems) {
    final rows = systems;
    for (var i = 0; i < rows.length; i++) {
      final row = rows is _Systems<S>
          ? rows.rows[i].metrics
          : _metrics(rows[i]);
      metrics.add(row);
      offsets.add(offsets.last + row.height);
    }
  }
  final List<S> systems;
  final metrics = <RowMetrics>[];
  final offsets = <double>[0];
  double? headerHeight;

  int find(bool Function(int) before) {
    var lo = 0, hi = metrics.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (before(mid)) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  // A sustained final column belongs to this row until the next one starts.
  int atPosition(int bar, num tick) => find((i) {
    if (i + 1 == metrics.length) return false;
    final next = metrics[i + 1];
    return next.first < bar || next.first == bar && next.tick <= tick;
  });
}

// Use actual piece identity (including which fragment of a split bar), not
// a hash alone. Two sequences have equal geometry only within one reflow.
class _Group {
  _Group(this.pieces);
  final List<BarPiece> pieces;
  @override
  int get hashCode => Object.hashAll(pieces);
  @override
  bool operator ==(Object other) =>
      other is _Group && listEquals(pieces, other.pieces);
}

List<S> reflow<C extends ScoreColumn, S extends ScoreSystem>({
  required int length,
  required List<int>? patterns,
  required WrittenLinks links,
  required List<BarPiece<C>> Function(int) measure,
  required List<int> Function(List<BarPiece<C>>) breaks,
  required S Function(List<BarPiece<C>>, List<WrittenLink>) place,
}) {
  if (patterns == null) {
    final pieces = [for (var i = 0; i < length; i++) ...measure(i)];
    return List.unmodifiable([
      for (final (group, active) in links.systems(pieces, breaks(pieces)))
        place(group, active),
    ]);
  }
  final actual = List<List<BarPiece<C>>?>.filled(length, null);
  List<BarPiece<C>> bar(int i) => actual[i] ??= measure(i);
  final pieces = <BarPiece<C>>[], indices = <(int, int)>[];
  final remaining = List.filled(length, 0);
  for (var i = 0; i < length; i++) {
    final shape = bar(patterns[i]);
    pieces.addAll(shape);
    remaining[i] = shape.length;
    for (var j = 0; j < shape.length; j++) {
      indices.add((i, j));
    }
  }
  // Release the intermediate columns once all fragments of a measure
  // have been placed, even when systems are requested out of order.
  BarPiece<C> fragment(int j) {
    final (i, k) = indices[j];
    final piece = bar(i)[k];
    if (--remaining[i] == 0) actual[i] = null;
    return piece;
  }

  final next = breaks(pieces);
  final known = <_Group, S>{};
  final rows = <_Row<S>>[];
  for (var i = 0; i < pieces.length; i = next[i]) {
    final key = _Group(pieces.sublist(i, next[i]));
    S build() =>
        place([for (var j = i; j < next[i]; j++) fragment(j)], const []);
    final template = known[key];
    if (template == null) {
      final row = known[key] = build();
      rows.add(_Row(_metrics(row), () => row));
    } else {
      final shift = indices[i].$1 - template.firstMeasure;
      rows.add(_Row(_metrics(template, shift), build));
    }
  }
  return _Systems(rows);
}
