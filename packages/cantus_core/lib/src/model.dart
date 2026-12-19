import 'beat_grid.dart';
import 'notation.dart';

/// A voice label is local to its part and staff.
typedef Voice = ({String part, String staff, String voice});
typedef Pitch = ({String step, int octave, double alter});
typedef Lyric = ({String text, String? extend, Set<int>? passes});

/// Written coordinates are measure-relative integer ticks. Null pitch is a rest.
/// Grace notes have zero written length and independent performed durations.
typedef ScoreNote = ({
  String id,
  Voice voice,
  int start,
  int length,
  Pitch? pitch,
  Map<String, Lyric> lyrics,
});

/// A non-nested repeat over [start, end), with an optional first ending.
typedef RepeatRange = ({
  int start,
  int end,
  int times,
  int? firstEnding,
  int? secondEndingEnd,
});

/// Written strokes only. Repeat navigation is stored separately.
enum BarlineStyle { regular, lightLight, lightHeavy }

final class Measure {
  /// Explicit closing style, or null for the usual inferred barline.
  final BarlineStyle? rightBarline;

  /// All parts marking the start of this ending request a hidden bracket.
  final bool hideEnding;

  /// A discontinued ending has no closing hook.
  final bool endingDiscontinued;

  /// Explicit after-jump policy of a backward repeat on this measure.
  final bool? repeatAfterJump;
  final int length;
  final String? number;
  final bool implicit;
  final double tempo;

  /// Changes strictly inside the measure. [tempo] applies at tick zero.
  final List<TempoChange> tempoChanges;
  final List<DirectionWords> words;
  final List<DynamicMark> dynamics;
  final List<HarmonyMark> harmonies;
  final Map<Staff, StaffAttributes> staves;

  /// All voices share one playback clock. An explicit free staff silences
  /// its pulse without changing the written notes or their durations.
  late final bool freeTime = staves.values.any((s) => s.freeTime);
  final List<ScoreNote> notes;
  final List<ClefChange> clefChanges;
  late final bool hasGraceNotes = notes.any((n) => n.length == 0);

  Measure(
    this.length,
    this.tempo,
    Iterable<ScoreNote> notes, {
    this.number,
    this.rightBarline,
    this.hideEnding = false,
    this.endingDiscontinued = false,
    this.repeatAfterJump,
    this.implicit = false,
    Map<Staff, StaffAttributes> staves = const {},
    Iterable<ClefChange> clefChanges = const [],
    Iterable<TempoChange> tempoChanges = const [],
    Iterable<DirectionWords> words = const [],
    Iterable<DynamicMark> dynamics = const [],
    Iterable<HarmonyMark> harmonies = const [],
  }) : notes = _ordered(notes, (note) => note.start),
       staves = Map.unmodifiable(staves),
       clefChanges = clefChanges.isEmpty
           ? const []
           : _ordered(clefChanges, (c) => c.tick),
       tempoChanges = List.unmodifiable(tempoChanges),
       words = words.isEmpty ? const [] : _ordered(words, (w) => w.tick),
       dynamics = _ordered(dynamics, (mark) => mark.tick),
       harmonies = _ordered(harmonies, (mark) => mark.tick) {
    if (length <= 0 ||
        !tempo.isFinite ||
        tempo <= 0 ||
        this.notes.any(
          (n) =>
              n.start < 0 ||
              n.length < 0 ||
              n.length == 0 && n.pitch == null ||
              n.length > length - n.start,
        )) {
      throw ArgumentError('Invalid measure');
    }
    if (this.clefChanges.any((c) => c.tick <= 0 || c.tick > length)) {
      throw ArgumentError('Invalid clef change');
    }
    if (this.words.any(
      (w) => w.tick < 0 || w.tick > length || w.text.trim().isEmpty,
    )) {
      throw ArgumentError('Invalid words direction');
    }
    if (this.harmonies.any(
      (h) => h.tick < 0 || h.tick >= length || h.text.trim().isEmpty,
    )) {
      throw ArgumentError('Invalid harmony mark');
    }
    var previous = 0;
    for (final change in this.tempoChanges) {
      if (change.tick <= previous ||
          change.tick >= length ||
          !change.bpm.isFinite ||
          change.bpm <= 0) {
        throw ArgumentError('Invalid tempo change');
      }
      previous = change.tick;
    }
  }

  // Preserve source order at the same tick for chord roots and successive
  // dynamic marks. List.sort alone does not preserve ties.
  static List<T> _ordered<T>(Iterable<T> items, int Function(T) tick) {
    final indexed = items.indexed.toList()
      ..sort((a, b) {
        final order = tick(a.$2).compareTo(tick(b.$2));
        return order == 0 ? a.$1.compareTo(b.$1) : order;
      });
    return List.unmodifiable(indexed.map((entry) => entry.$2));
  }

  /// Filter by the source part and, when specified, the source staff.
  Iterable<HarmonyMark> harmoniesFor(Set<Voice>? voices) =>
      voices == null || harmonies.isEmpty
      ? harmonies
      : harmonies.where(
          (h) => voices.any(
            (v) => v.part == h.part && (h.staff == null || v.staff == h.staff),
          ),
        );

  Iterable<DirectionWords> wordsFor(Set<Voice>? voices) =>
      voices == null || words.isEmpty
      ? words
      : words.where(
          (w) => voices.any(
            (v) =>
                v.part == w.part &&
                (w.staff == null || w.staff == v.staff) &&
                (w.voice == null || w.voice == v.voice),
          ),
        );

  StaffAttributes staffFor(Voice voice) =>
      staves[(part: voice.part, staff: voice.staff)] ?? const StaffAttributes();

  /// Effective attributes at a written tick, including a clef on that tick.
  StaffAttributes staffAt(Voice voice, int tick) {
    final initial = staffFor(voice);
    for (final c in clefChanges.reversed) {
      if (c.tick <= tick &&
          c.staff.part == voice.part &&
          c.staff.staff == voice.staff) {
        return initial.withClef(c.clef);
      }
    }
    return initial;
  }

  /// Sounding pitch in MIDI semitones, preserving fractional alterations.
  double? soundingMidi(ScoreNote note) {
    final pitch = note.pitch;
    if (pitch == null) return null;
    const offsets = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11};
    final transposition = staffFor(note.voice).transpose;
    return (pitch.octave + 1 + (transposition?.octaveChange ?? 0)) * 12 +
        offsets[pitch.step]! +
        pitch.alter +
        (transposition?.chromatic ?? 0.0);
  }
}

/// One backward jump with an inclusive return endpoint (Fine or To Coda).
/// A null segno means D.C. The optional Coda follows the jump measure.
typedef JumpRoute = ({int? segno, int jump, int until, int? coda});

final class Score {
  final int ticksPerQuarter;

  /// Whole-score pass count for legacy callers. See [repeats] for sections.
  final int passes;
  final List<Measure> measures;
  final String? title;
  final List<Creator> creators;
  final Map<String, ScorePart> parts;
  final Map<String, NoteNotation> notation;

  /// Place a shared numbered-notation lyric block after this part if visible.
  final String? jianpuLyricsAfterPart;

  /// Part carrying the original common numbered-notation lyric anchors.
  final String? jianpuSharedLyricPart;

  /// Omit the numbered-notation heading tempo for an unmarked source.
  final bool jianpuHideInitialTempo;
  final List<RepeatRange> repeats;

  /// Zero-based, inclusive Fine preceding a D.C. at the end of the score.
  final int? daCapoFine;

  /// Structured navigation other than the simple D.C. al Fine convention.
  final JumpRoute? jumpRoute;

  /// Printed lines in a multi-verse free-time section following Fine.
  /// Empty for ordinary D.C. al Fine (one return).
  late final List<String> daCapoVerses = _daCapoVerses();
  final List<ScoreDiagnostic> diagnostics;

  /// Includes voices that have no lyrics. Iteration follows source order.
  late final Map<Voice, Set<String>> lyricLines;
  Iterable<Voice> get voices => lyricLines.keys;

  Score(
    this.ticksPerQuarter,
    this.passes,
    Iterable<Measure> measures, {
    this.title,
    Iterable<Creator> creators = const [],
    Map<String, ScorePart> parts = const {},
    Map<String, NoteNotation> notation = const {},
    this.jianpuLyricsAfterPart,
    this.jianpuSharedLyricPart,
    this.jianpuHideInitialTempo = false,
    Iterable<RepeatRange> repeats = const [],
    this.daCapoFine,
    this.jumpRoute,
    Iterable<ScoreDiagnostic> diagnostics = const [],
    Iterable<Voice>? voiceOrder,
  }) : measures = List.unmodifiable(measures),
       creators = List.unmodifiable(creators),
       parts = Map.unmodifiable(parts),
       notation = Map.unmodifiable(notation),
       repeats = List.unmodifiable(repeats),
       diagnostics = List.unmodifiable(diagnostics) {
    lyricLines = _indexLyrics(this.measures, voiceOrder);
    if (ticksPerQuarter <= 0 || passes <= 0) {
      throw ArgumentError('Invalid timebase or pass count');
    }
    if (daCapoFine case final fine?) {
      if (fine < 0 ||
          fine >= this.measures.length - 1 ||
          this.repeats.isNotEmpty ||
          passes != 1) {
        throw ArgumentError('Invalid D.C. al Fine');
      }
    }
    final route = jumpRoute;
    if (route != null &&
        (daCapoFine != null ||
            passes != 1 ||
            (route.segno ?? 0) < 0 ||
            (route.segno ?? 0) > route.until ||
            route.until >= route.jump ||
            route.jump >= this.measures.length ||
            (route.coda ?? this.measures.length) != route.jump + 1 ||
            route.coda == this.measures.length)) {
      throw ArgumentError('Invalid jump route');
    }
    var end = 0;
    for (final r in this.repeats) {
      final ending = r.firstEnding;
      if (r.start < end ||
          r.end <= r.start ||
          r.end > this.measures.length ||
          r.times < 1 ||
          r.times > 16 ||
          (ending != null &&
              (ending <= r.start || ending >= r.end || r.times != 2)) ||
          ((r.secondEndingEnd == null) != (ending == null)) ||
          (r.secondEndingEnd != null &&
              (r.secondEndingEnd! <= r.end ||
                  r.secondEndingEnd! > this.measures.length))) {
        throw ArgumentError('Invalid repeat range');
      }
      if (route != null &&
          (ending != null ||
              r.end > route.jump ||
              r.start < (route.segno ?? 0) && r.end > (route.segno ?? 0) ||
              r.start <= route.until && r.end > route.until + 1 ||
              // A second backward jump cannot share the return exit.
              r.end == route.until + 1 &&
                  this.measures[r.end - 1].repeatAfterJump == true ||
              r.start >= (route.segno ?? 0) &&
                  r.start <= route.until &&
                  this.measures[r.end - 1].repeatAfterJump == null)) {
        throw UnsupportedError(
          'Repeat conflicts with a jump boundary or lacks after-jump',
        );
      }
      end = r.secondEndingEnd ?? r.end;
    }
  }

  List<String> _daCapoVerses() {
    final fine = daCapoFine;
    if (fine == null) return const [];
    // A D.C. alone never multiplies visits by the number of lyric lines.
    // Recognize a shared refrain only when the entire tail is unmetered.
    if (measures.skip(fine + 1).any((m) => !m.freeTime)) return const [];
    ScoreNote? first;
    for (final (i, bar) in measures.indexed) {
      for (final n in bar.notes) {
        if (n.lyrics.length < 2) continue;
        if (i <= fine) return const [];
        if (n.lyrics.length > 16) {
          throw UnsupportedError('Too many D.C. verses');
        }
        // A union of conflicting labels can invent a verse, even within
        // one voice. Fall back to a single return when the rows disagree.
        first ??= n;
        if (first.lyrics.length != n.lyrics.length ||
            !n.lyrics.keys.every(first.lyrics.containsKey)) {
          return const [];
        }
      }
    }
    if (first == null) return const [];
    return List.unmodifiable(
      lyricLines[first.voice]!.where(first.lyrics.containsKey),
    );
  }

  static Map<Voice, Set<String>> _indexLyrics(
    Iterable<Measure> measures,
    Iterable<Voice>? order,
  ) {
    final lines = <Voice, Set<String>>{
      if (order != null)
        for (final voice in order) voice: <String>{},
    };
    for (final measure in measures) {
      for (final note in measure.notes) {
        (lines[note.voice] ??= {}).addAll(note.lyrics.keys);
      }
    }
    return Map.unmodifiable({
      for (final e in lines.entries) e.key: Set<String>.unmodifiable(e.value),
    });
  }

  /// Sorted, distinct written ticks for [columns], including both bar edges.
  List<int> columnTicks(
    int measure, {
    Set<Voice>? voices,
    bool includeHarmonies = true,
  }) {
    final bar = measures[measure];
    final ticks = <int>{0, bar.length};
    for (final w in bar.wordsFor(voices)) {
      ticks.add(w.tick);
    }
    if (includeHarmonies) {
      for (final h in bar.harmoniesFor(voices)) {
        ticks.add(h.tick);
      }
    }
    final meters = <TimeSignature?>{};
    for (final note in bar.notes) {
      if (voices != null && !voices.contains(note.voice)) continue;
      ticks.add(note.start);
      meters.add(bar.staffFor(note.voice).time);
    }
    if (meters.isEmpty) {
      for (final staff in bar.staves.entries) {
        if (voices == null ||
            voices.any(
              (v) => v.part == staff.key.part && v.staff == staff.key.staff,
            )) {
          meters.add(staff.value.time);
        }
      }
    }
    if (meters.length > 1) meters.remove(null);
    if (meters.isEmpty) meters.add(null);
    if (!bar.freeTime) {
      for (final meter in meters) {
        for (final beat in beatGrid(meter, ticksPerQuarter, bar.length)) {
          ticks.add(beat.tick);
        }
      }
    }
    return ticks.toList()..sort();
  }

  /// Shared horizontal anchors for the given visible voices.
  Map<int, double> columns(
    int measure,
    double width, {
    double minGap = 20,
    Set<Voice>? voices,
    bool includeHarmonies = true,
  }) {
    final ticks = columnTicks(
      measure,
      voices: voices,
      includeHarmonies: includeHarmonies,
    );
    final extra = width - minGap * (ticks.length - 1);
    if (!width.isFinite ||
        width <= 0 ||
        !minGap.isFinite ||
        minGap < 0 ||
        extra < 0) {
      throw ArgumentError('Invalid or insufficient space for measure');
    }
    final length = measures[measure].length;
    return {
      for (var i = 0; i < ticks.length; i++)
        ticks[i]: i * minGap + extra * ticks[i] / length,
    };
  }
}
