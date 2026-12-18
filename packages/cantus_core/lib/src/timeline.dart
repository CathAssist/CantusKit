import 'dart:math' as math;

import 'beat_grid.dart';
import 'model.dart';
import 'notation.dart';
import 'performance.dart';

part 'grace.dart';

/// One visit to a written note. The end is exclusive.
typedef Occurrence = ({
  ScoreNote note,
  int measure,
  int pass,
  Duration start,
  Duration end,
  String lyric,
  String? lyricSourceId,
});

/// One pitched attack and its release after joining consecutive sound ties.
/// Written notes remain separate in [Timeline.events] for highlighting.
typedef SoundingNote = ({Occurrence attack, double midi, Duration end});

/// The requested line is null for automatic, per-note line selection.
/// A visit exists even if the measure consists entirely of forward gaps.
typedef MeasureVisit = ({
  int measure,
  int pass,
  String? verse,
  Duration start,
  Duration end,
});

/// A beat group in a performed measure. `tick` is relative to the bar,
/// `start` is absolute score time, before the player's speed adjustment.
typedef Beat = ({MeasureVisit visit, int tick, Duration start, bool downbeat});

/// Compile once and query with an absolute position, independently of the UI.
final class Timeline {
  final Score _score;
  final List<Occurrence> events;
  final List<SoundingNote> soundingNotes;
  final List<MeasureVisit> visits;
  final List<_MeasureClock> _clocks;
  final Duration duration;
  final List<Duration> _latestEnd;
  final Map<Occurrence, String> _lines;
  // Index contiguous event ranges by written measure, not individual
  // attacks. The total number of ranges is bounded by the visit limit.
  final Map<int, List<(int, int)>> _ranges;

  Timeline._(
    this._score,
    this.events,
    this.soundingNotes,
    this.visits,
    this._clocks,
    this.duration,
    this._latestEnd,
    this._lines,
    this._ranges,
  );

  /// The source lyric number, including for a melisma or fixed refrain.
  /// Pair with event.lyricSourceId to highlight the correct printed syllable.
  String? lyricLineOf(Occurrence event) => _lines[event];

  /// A section's line overrides [verse]. Otherwise use the pass number or
  /// reuse the only lyric line. MusicXML time-only always filters real passes.
  /// With [reuseSharedEndings], fixed verses can share the first printed
  /// line once the other lines have ended. Set false for strict
  /// line selection. The visit retains the requested verse either way.
  factory Timeline(
    Score score, {
    String? verse,
    PerformancePlan? plan,
    bool reuseSharedEndings = true,
  }) {
    if (verse?.trim().isEmpty == true) throw ArgumentError.value(verse);
    final events = <Occurrence>[];
    final ranges = <int, List<(int, int)>>{};
    final visits = <MeasureVisit>[];
    final clocks = <_MeasureClock>[];
    final latest = <Duration>[];
    final lines = <Occurrence, String>{};
    final lyrics = _LyricCursor(score, reuseSharedEndings);
    final ties = _TieCursor();
    var elapsed = 0.0;
    var longest = Duration.zero;
    for (final step in performanceSteps(score, plan, verse)) {
      final index = step.measure;
      final pass = step.pass;
      final line = step.verse;
      final bar = score.measures[index];
      if (visits.length >= 100000 ||
          events.length + bar.notes.length > 1000000) {
        throw UnsupportedError('Excessive performance expansion');
      }
      final jump = visits.isNotEmpty && visits.last.measure + 1 != index;
      final changeLine = visits.isNotEmpty && visits.last.verse != line;
      if (jump || changeLine) {
        lyrics.reset();
      }
      if (jump) {
        ties.reset();
      } else if (changeLine) {
        ties.clearLyrics();
      }
      final clock = _MeasureClock(bar, score.ticksPerQuarter, elapsed);
      clocks.add(clock);
      visits.add((
        measure: index,
        pass: pass,
        verse: line,
        start: clock.at(0),
        end: clock.at(bar.length),
      ));
      final first = events.length;
      final timing = bar.hasGraceNotes
          ? _GraceTiming(score, bar, clock, pass, index)
          : null;
      for (final note in timing?.ordered ?? bar.notes) {
        final details = score.notation[note.id];
        if (!(details?.passes?.contains(pass) ?? true)) continue;
        final start = timing?.starts[note.id] ?? clock.at(note.start);
        final midi = bar.soundingMidi(note);
        final continuation = ties.match(note.voice, midi, start, details, pass);
        final host = timing?.hosts[note.id];
        var lyric = host != null && note.lyrics.isEmpty
            ? lyrics.preview(host, index, line, pass)
            : lyrics.read(
                note,
                index,
                line,
                pass,
                details?.chordRootId != null,
              );
        if (note.lyrics.isEmpty) lyric ??= continuation?.lyric;
        final end = timing?.ends[note.id] ?? clock.at(note.start + note.length);
        final event = (
          note: note,
          measure: index,
          pass: pass,
          start: start,
          end: end,
          lyric: lyric?.text ?? '',
          lyricSourceId: lyric?.source,
        );
        events.add(event);
        if (midi != null) {
          ties.add(event, midi, continuation?.index, details, lyric);
        }
        if (lyric != null) lines[event] = lyric.line;
        if (end > longest) longest = end;
        latest.add(longest);
      }
      if (events.length > first) {
        (ranges[index] ??= []).add((first, events.length));
      }
      elapsed = clock.micros(bar.length);
    }
    return Timeline._(
      score,
      List.unmodifiable(events),
      List.unmodifiable(ties.notes),
      List.unmodifiable(visits),
      clocks,
      Duration(microseconds: elapsed.round()),
      latest,
      lines,
      ranges,
    );
  }

  /// One pulse per beat group, even through sustained notes and silent gaps.
  /// Use the first available staff meter, or quarters if none is specified.
  /// Explicit free time has no pulses.
  /// Compute lazily so readers that only need notes pay no expansion cost.
  Iterable<Beat> get beats sync* {
    var count = 0;
    for (final (index, visit) in visits.indexed) {
      final bar = _score.measures[visit.measure];
      if (bar.freeTime) continue;
      final meter = bar.staves.values.map((s) => s.time).nonNulls.firstOrNull;
      final grid = beatGrid(
        meter,
        _score.ticksPerQuarter,
        bar.length,
        pickup: visit.measure == 0 && (bar.implicit || bar.number == '0'),
      );
      for (final beat in grid) {
        if (++count > 1000000) {
          throw UnsupportedError('Excessive beat expansion');
        }
        yield (
          visit: visit,
          tick: beat.tick,
          start: _clocks[index].at(beat.tick),
          downbeat: beat.downbeat,
        );
      }
    }
  }

  /// Events for all visits to one zero-based written measure in performance
  /// order. Skipped measures and visits with no active notes yield nothing.
  Iterable<Occurrence> eventsInMeasure(int measure) sync* {
    final ranges = _ranges[measure];
    if (ranges == null) return;
    for (final (start, end) in ranges) {
      for (var i = start; i < end; i++) {
        yield events[i];
      }
    }
  }

  /// Zero-based index in [visits], including repeats and silent gaps.
  /// Returns null before the start and at or beyond [duration].
  int? visitIndexAt(Duration position) {
    if (position < Duration.zero || position >= duration) return null;
    var lo = 0, hi = visits.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (visits[mid].end <= position) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  MeasureVisit? visitAt(Duration position) {
    final index = visitIndexAt(position);
    return index == null ? null : visits[index];
  }

  /// Continuous written position, including rests and silent gaps. Grace
  /// notes borrow time within this grid without changing the written tempo.
  ({int measure, double tick})? writtenPositionAt(Duration position) {
    final index = visitIndexAt(position);
    if (index == null) return null;
    return (
      measure: visits[index].measure,
      tick: _clocks[index].tickAt(position),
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

typedef _TieStart = ({int index, _Syllable? lyric});

/// Only a matching, adjacent tie start suppresses an attack. An isolated
/// stop (including when entering midway through a score) still sounds.
final class _TieCursor {
  final notes = <SoundingNote>[];
  final _open = <(Voice, double), _TieStart>{};

  void reset() => _open.clear();
  void clearLyrics() =>
      _open.updateAll((_, tie) => (index: tie.index, lyric: null));

  bool _has(NoteNotation? details, String type, int pass) =>
      details?.ties.any(
        (tie) => tie.type == type && (tie.passes?.contains(pass) ?? true),
      ) ??
      false;

  _TieStart? match(
    Voice voice,
    double? midi,
    Duration start,
    NoteNotation? details,
    int pass,
  ) {
    if (midi == null || !_has(details, 'stop', pass)) return null;
    final tie = _open.remove((voice, midi));
    return tie != null && notes[tie.index].end == start ? tie : null;
  }

  void add(
    Occurrence event,
    double midi,
    int? continuation,
    NoteNotation? details,
    _Syllable? lyric,
  ) {
    final index = continuation ?? notes.length;
    final tied = _has(details, 'start', event.pass);
    // Gate only the released segment. A tie start must still reach the
    // next attack exactly for matching, regardless of its articulation.
    var end = event.end;
    if (!tied &&
        details != null &&
        details.marks.any((m) => m.kind == NoteMarkKind.staccato)) {
      end -= (end - event.start) ~/ 2;
    }
    if (continuation == null) {
      notes.add((attack: event, midi: midi, end: end));
    } else {
      notes[index] = (attack: notes[index].attack, midi: midi, end: end);
    }
    if (tied) {
      _open[(event.note.voice, midi)] = (index: index, lyric: lyric);
    }
  }
}

typedef _Syllable = ({String text, String source, String line});

typedef _VerseBoundary = ({
  int measure,
  int tick,
  String firstLine,
  Map<String, Lyric> verses,
});

final class _LyricCursor {
  _LyricCursor(this.score, this.reuseSharedEndings);
  final Score score;
  final bool reuseSharedEndings;

  // Compute only when a fixed verse encounters a single printed line.
  // Use written positions, so a seek, reordered verse or partial route
  // starting in the ending gives the same result as a full performance.
  late final _boundaries = _verseBoundaries();

  Map<Voice, _VerseBoundary> _verseBoundaries() {
    final result = <Voice, _VerseBoundary>{};
    for (final (index, bar) in score.measures.indexed) {
      for (final note in bar.notes) {
        if (note.pitch == null || note.lyrics.isEmpty) continue;
        final voice = note.voice;
        final last = result[voice];
        if (note.lyrics.length > 1) {
          // Match the renderer's row order even if XML children are reordered.
          final line = score.lyricLines[voice]!.firstWhere(
            note.lyrics.containsKey,
          );
          result[voice] = (
            measure: index,
            tick: note.start,
            firstLine: line,
            verses: note.lyrics,
          );
        } else if (last != null && !note.lyrics.containsKey(last.firstLine)) {
          // A later verse-specific syllable or extend stop means the preceding
          // first-line-only notes were still part of the verse.
          result[voice] = (
            measure: index,
            tick: note.start,
            firstLine: last.firstLine,
            verses: last.verses,
          );
        }
      }
    }
    return result;
  }

  String _line(ScoreNote note, int measure, String? verse, int pass) {
    final lines = note.lyrics;
    if (verse == null) return lines.length == 1 ? lines.keys.single : '$pass';
    if (!reuseSharedEndings || lines.length != 1 || lines.containsKey(verse)) {
      return verse;
    }
    final last = _boundaries[note.voice];
    if (last != null &&
        (measure > last.measure ||
            measure == last.measure && note.start > last.tick) &&
        last.verses.containsKey(verse) &&
        lines.containsKey(last.firstLine)) {
      return last.firstLine;
    }
    return verse;
  }

  // Only one selected line per voice is active. A bare intervening note
  // has no line number and must follow the extension's original line.
  final _open = <Voice, _Syllable>{};

  void reset() => _open.clear();

  // A front grace starts the syllable on the beat. Preview the principal
  // note without consuming an extension or moving the lyric cursor twice.
  _Syllable? preview(ScoreNote host, int measure, String? verse, int pass) {
    final saved = _open[host.voice];
    final result = read(host, measure, verse, pass, false);
    if (saved == null) {
      _open.remove(host.voice);
    } else {
      _open[host.voice] = saved;
    }
    return result;
  }

  _Syllable? read(
    ScoreNote note,
    int measure,
    String? verse,
    int pass,
    bool chordTone,
  ) {
    if (note.pitch == null) {
      _open.remove(note.voice);
      return null;
    }
    final lines = note.lyrics;
    final open = _open[note.voice];
    if (lines.isEmpty) return chordTone ? null : open;
    final line = _line(note, measure, verse, pass);
    final lyric = lines[line];
    if (lyric == null) {
      return !chordTone && open?.line == line ? open : null;
    }
    if (!(lyric.passes?.contains(pass) ?? true)) {
      _open.remove(note.voice);
      return null;
    }
    final type = lyric.extend;
    _Syllable? result;
    if (lyric.text.isNotEmpty) {
      result = (text: lyric.text, source: note.id, line: line);
    } else if ((type == 'continue' || type == 'stop') && open?.line == line) {
      result = open;
    }
    if ((type == 'start' || type == 'continue') && result != null) {
      _open[note.voice] = result;
    } else {
      _open.remove(note.voice);
    }
    return result;
  }
}

/// Piecewise linear conversion handles sustained notes crossing tempo changes.
/// Carry fractional microseconds across measures, rounding only on output.
final class _MeasureClock {
  final _segments = <({int tick, double offset, double unit})>[];

  _MeasureClock(Measure bar, int ppq, double start) {
    double unit(double bpm) => Duration.microsecondsPerMinute / (bpm * ppq);
    _segments.add((tick: 0, offset: start, unit: unit(bar.tempo)));
    for (final change in bar.tempoChanges) {
      _segments.add((
        tick: change.tick,
        offset: micros(change.tick),
        unit: unit(change.bpm),
      ));
    }
  }

  double micros(int tick) {
    int lo = 0, hi = _segments.length;
    while (lo + 1 < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_segments[mid].tick <= tick) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final segment = _segments[lo];
    return segment.offset + (tick - segment.tick) * segment.unit;
  }

  Duration at(int tick) => Duration(microseconds: micros(tick).round());

  double tickAt(Duration position) {
    final us = position.inMicroseconds;
    int lo = 0, hi = _segments.length;
    while (lo + 1 < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_segments[mid].offset.round() <= us) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final segment = _segments[lo];
    final tick = segment.tick + (us - segment.offset) / segment.unit;
    // Match the rounded attack time exactly at a column or line break.
    final nearest = tick.round();
    return at(nearest) == position ? nearest.toDouble() : tick;
  }
}
