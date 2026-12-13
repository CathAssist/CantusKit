import 'model.dart';

/// A written note may occur once per pass. The end is exclusive.
typedef Occurrence = ({
  ScoreNote note,
  int measure,
  int pass,
  Duration start,
  Duration end,
  String lyric,
  String? lyricSourceId,
});

/// Compiles a score once. Queries take an absolute audio position so that
/// seeking does not depend on previous frames or on which voices are muted.
final class Timeline {
  final List<Occurrence> events;
  final Duration duration;
  final List<Duration> _latestEnd;
  Timeline._(this.events, this.duration, this._latestEnd);

  /// By default select the pass-numbered line, falling back to a sole line.
  /// Specify [verse] for a fixed line. time-only still filters physical passes.
  factory Timeline(Score score, {String? verse}) {
    final events = <Occurrence>[];
    final latest = <Duration>[];
    var elapsed = 0.0;
    var longest = Duration.zero;
    for (var pass = 1; pass <= score.passes; pass++) {
      final open = <(Voice, String), ({String text, String source})>{};
      for (final (index, bar) in score.measures.indexed) {
        final unit =
            Duration.microsecondsPerMinute /
            (bar.tempo * score.ticksPerQuarter);
        Duration at(int tick) =>
            Duration(microseconds: (elapsed + tick * unit).round());
        for (final note in bar.notes) {
          final lines = note.lyrics;
          final line =
              verse ?? (lines.length == 1 ? lines.keys.single : '$pass');
          final lyric = lines[line];
          final key = (note.voice, line);
          String text = '';
          String? source;
          if (note.pitch == null) {
            open.removeWhere((k, _) => k.$1 == note.voice);
          } else if (lyric != null && (lyric.passes?.contains(pass) ?? true)) {
            final type = lyric.extend;
            if (lyric.text.isNotEmpty) {
              text = lyric.text;
              source = note.id;
            } else if (type == 'continue' || type == 'stop') {
              text = open[key]?.text ?? '';
              source = open[key]?.source;
            }
            if ((type == 'start' || type == 'continue') && source != null) {
              open[key] = (text: text, source: source);
            } else {
              open.remove(key);
            }
          }
          final end = at(note.start + note.length);
          events.add((
            note: note,
            measure: index,
            pass: pass,
            start: at(note.start),
            end: end,
            lyric: text,
            lyricSourceId: source,
          ));
          if (end > longest) longest = end;
          latest.add(longest);
        }
        elapsed += bar.length * unit;
      }
    }
    return Timeline._(
      List.unmodifiable(events),
      Duration(microseconds: elapsed.round()),
      latest,
    );
  }

  /// Includes rests so the caller can decide whether to highlight them.
  List<Occurrence> activeAt(Duration position) {
    var lo = 0, hi = events.length;
    // Skip the prefix in which every note has already ended.
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_latestEnd[mid] <= position) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final result = <Occurrence>[];
    for (int i = lo; i < events.length && events[i].start <= position; i++) {
      if (position < events[i].end) result.add(events[i]);
    }
    return result;
  }
}
