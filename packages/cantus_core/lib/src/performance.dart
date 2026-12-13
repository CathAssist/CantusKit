import 'model.dart';

/// One traversal of the half-open, zero-based measure range [start, end).
/// A fixed lyric line is independent of the number of visits to the measure.
final class PerformanceSection {
  final int start;
  final int end;
  final String? verse;

  const PerformanceSection(this.start, this.end, {this.verse});
}

/// An explicit itinerary replaces written repeats. Reuse sections to play
/// the same passage with different verse lines or a fixed refrain.
final class PerformancePlan {
  final List<PerformanceSection> sections;

  PerformancePlan(Iterable<PerformanceSection> sections)
    : sections = List.unmodifiable(sections) {
    if (this.sections.isEmpty) throw ArgumentError('Empty performance plan');
    for (final s in this.sections) {
      if (s.start < 0 || s.end <= s.start || s.verse?.trim().isEmpty == true) {
        throw ArgumentError('Invalid performance section');
      }
    }
  }

  /// Sing the full written score once for each selected line.
  factory PerformancePlan.verses(Score score, Iterable<String> lines) =>
      PerformancePlan(
        lines.map(
          (line) => PerformanceSection(0, score.measures.length, verse: line),
        ),
      );
}

typedef MeasureStep = ({int measure, int pass, String? verse});

/// The automatic route uses local repeat passes (including both endings).
/// Explicit routes count actual visits per written measure.
Iterable<MeasureStep> performanceSteps(
  Score score,
  PerformancePlan? plan,
) sync* {
  final size = score.measures.length;
  if (plan != null) {
    final visits = List.filled(size, 0);
    for (final s in plan.sections) {
      if (s.end > size) throw RangeError.range(s.end, 1, size, 'section.end');
      for (int i = s.start; i < s.end; i++) {
        yield (measure: i, pass: ++visits[i], verse: s.verse);
      }
    }
    return;
  }
  if (size == 0) return;
  if (score.repeats.isEmpty) {
    for (int pass = 1; pass <= score.passes; pass++) {
      for (int i = 0; i < size; i++) {
        yield (measure: i, pass: pass, verse: null);
      }
    }
    return;
  }
  int i = 0;
  for (final repeat in score.repeats) {
    while (i < repeat.start) {
      yield (measure: i++, pass: 1, verse: null);
    }
    for (int pass = 1; pass <= repeat.times; pass++) {
      final end = pass == 2 ? repeat.firstEnding ?? repeat.end : repeat.end;
      for (int j = repeat.start; j < end; j++) {
        yield (measure: j, pass: pass, verse: null);
      }
    }
    i = repeat.end;
    while (i < (repeat.secondEndingEnd ?? repeat.end)) {
      yield (measure: i++, pass: 2, verse: null);
    }
  }
  while (i < size) {
    yield (measure: i++, pass: 1, verse: null);
  }
}
