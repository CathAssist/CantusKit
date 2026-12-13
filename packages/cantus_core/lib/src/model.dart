/// A voice label is local to its part and staff.
typedef Voice = ({String part, String staff, String voice});
typedef Pitch = ({String step, int octave, double alter});
typedef Lyric = ({String text, String? extend, Set<int>? passes});

/// Written coordinates are measure-relative integer ticks. Null pitch is a rest.
typedef ScoreNote = ({
  String id,
  Voice voice,
  int start,
  int length,
  Pitch? pitch,
  Map<String, Lyric> lyrics,
});

final class Measure {
  final int length;
  final double tempo;
  final List<ScoreNote> notes;
  Measure(this.length, this.tempo, Iterable<ScoreNote> notes)
    : notes = List.unmodifiable(
        notes.toList()..sort((a, b) => a.start.compareTo(b.start)),
      ) {
    if (length <= 0 ||
        !tempo.isFinite ||
        tempo <= 0 ||
        this.notes.any(
          (n) => n.start < 0 || n.length <= 0 || n.start + n.length > length,
        )) {
      throw ArgumentError('Invalid measure');
    }
  }
}

final class Score {
  final int ticksPerQuarter;
  final int passes;
  final List<Measure> measures;
  Score(this.ticksPerQuarter, this.passes, Iterable<Measure> measures)
    : measures = List.unmodifiable(measures) {
    if (ticksPerQuarter <= 0 || passes <= 0) {
      throw ArgumentError('Invalid timebase or pass count');
    }
  }

  /// All voices use the same horizontal anchors, including silent quarter
  /// boundaries for continuation dashes. Coordinates run from 0 to [width].
  Map<int, double> columns(int measure, double width, {double minGap = 20}) {
    final bar = measures[measure];
    if (bar.length > 4096 * ticksPerQuarter) {
      throw UnsupportedError('Too many anchors in measure $measure');
    }
    final ticks = <int>{
      for (int i = 0; i < bar.length; i += ticksPerQuarter) i,
      for (final n in bar.notes) n.start,
      bar.length,
    }.toList()..sort();
    final extra = width - minGap * (ticks.length - 1);
    if (!width.isFinite ||
        width <= 0 ||
        !minGap.isFinite ||
        minGap < 0 ||
        extra < 0) {
      throw ArgumentError('Invalid or insufficient space for measure $measure');
    }
    return {
      for (final (i, t) in ticks.indexed)
        t: i * minGap + extra * t / bar.length,
    };
  }
}
