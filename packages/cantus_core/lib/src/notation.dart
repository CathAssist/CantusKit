/// Metadata retained independently of layout and performance.
typedef Creator = ({String name, String? type});
typedef Staff = ({String part, String staff});
typedef KeySignature = ({int fifths, String? mode});
typedef Clef = ({String sign, int? line, int octaveChange});
typedef Transposition = ({int? diatonic, double chromatic, int octaveChange});

/// MIDI channel, bank and program retain their one-based MusicXML values.
final class Instrument {
  final String id;
  final String name;
  final int? channel;
  final int? bank;
  final int? program;
  final double? volume;
  final double? pan;

  const Instrument(
    this.id,
    this.name, {
    this.channel,
    this.bank,
    this.program,
    this.volume,
    this.pan,
  });
}

final class ScorePart {
  final String id;
  final String name;
  final String? abbreviation;
  final Map<String, Instrument> instruments;

  ScorePart(
    this.id,
    this.name, {
    this.abbreviation,
    Map<String, Instrument> instruments = const {},
  }) : instruments = Map.unmodifiable(instruments);
}

/// A single denominator, with optional explicit grouping such as 3+2/8.
final class TimeSignature {
  final int beats;
  final int beatType;
  final List<int> groups;

  TimeSignature(this.beats, this.beatType, {List<int>? groups})
    : groups = List.unmodifiable(groups ?? _defaultGroups(beats)) {
    if (beats < 1 ||
        beats > 4096 ||
        beatType < 1 ||
        this.groups.any((n) => n < 1) ||
        this.groups.fold<int>(0, (sum, n) => sum + n) != beats) {
      throw ArgumentError('Invalid time signature');
    }
  }

  static List<int> _defaultGroups(int beats) {
    if (beats < 1 || beats > 4096) throw ArgumentError.value(beats);
    final size = beats >= 6 && beats % 3 == 0 ? 3 : 1;
    return List.filled(beats ~/ size, size);
  }
}

/// Effective at the start of a measure, including inherited values.
final class StaffAttributes {
  final KeySignature? key;
  final TimeSignature? time;

  /// Explicit MusicXML senza-misura. Missing meter alone is not free time.
  final bool freeTime;
  final Clef? clef;
  final Transposition? transpose;

  const StaffAttributes({
    this.key,
    this.time,
    this.freeTime = false,
    this.clef,
    this.transpose,
  }) : assert(!freeTime || time == null);

  StaffAttributes withClef(Clef value) => StaffAttributes(
    key: key,
    time: time,
    freeTime: freeTime,
    clef: value,
    transpose: transpose,
  );
}

/// A change inside a measure, in score order even across backup/forward.
typedef ClefChange = ({int tick, Staff staff, Clef clef});

/// Percentages refer to the adjacent notes of the same voice.
typedef Grace = ({bool slash, double? stealPrevious, double? stealFollowing});

typedef TempoChange = ({int tick, double bpm});

/// A printed chord symbol. It does not add notes to the performance.
/// An omitted staff applies to the part as a whole.
typedef HarmonyMark = ({int tick, String part, String? staff, String text});

/// Printable words have no playback semantics.
typedef DirectionWords = ({
  int tick,
  String part,
  String? staff,
  String? voice,
  String text,
});

typedef DynamicMark = ({
  int tick,
  String part,
  String? staff,
  String? voice,
  String? symbol,
  double? percent,
});
typedef Beam = ({int number, String value});
typedef TimeModification = ({
  int actual,
  int normal,
  String? normalType,
  int normalDots,
});
typedef Tie = ({String type, Set<int>? passes});
typedef NotationLine = ({String type, int number});
typedef LyricSyllable = ({String text, String? syllabic, String? elision});

/// Printed symbols. Articulations may affect sound, never written lengths.
enum NoteMarkKind {
  fermata,
  shortFermata,
  longFermata,
  veryShortFermata,
  veryLongFermata,
  trill,
  turn,
  invertedTurn,
  mordent,
  invertedMordent,
  staccato,
  accent,
  breathMark,
  tremolo1,
  tremolo2,
  tremolo3,
  tenuto,
}

typedef NoteMark = ({NoteMarkKind kind, bool below});

/// Written details keyed by source note ID. The compact ScoreNote and Lyric
/// records remain usable with their original shapes.
final class NoteNotation {
  final String? type;
  final int dots;

  /// Signed dots printed on the original numbered score; null means derive
  /// the dots from pitch. Positive is above, negative below, zero is unmarked.
  final int? jianpuOctave;

  final String? accidental;
  final String? stem;
  final String? chordRootId;
  final Grace? grace;
  final List<String> instrumentIds;
  final double? dynamics;
  final Set<int>? passes;
  final List<Beam> beams;
  final TimeModification? timeModification;
  final List<Tie> ties;
  final List<NotationLine> tied;
  final List<NotationLine> slurs;
  final List<NotationLine> tuplets;
  final List<NoteMark> marks;
  final Map<String, List<LyricSyllable>> syllables;

  NoteNotation({
    this.type,
    this.dots = 0,
    this.jianpuOctave,
    this.accidental,
    this.stem,
    this.chordRootId,
    this.grace,
    Iterable<String> instrumentIds = const [],
    this.dynamics,
    Set<int>? passes,
    Iterable<Beam> beams = const [],
    this.timeModification,
    Iterable<Tie> ties = const [],
    Iterable<NotationLine> tied = const [],
    Iterable<NotationLine> slurs = const [],
    Iterable<NotationLine> tuplets = const [],
    Iterable<NoteMark> marks = const [],
    Map<String, List<LyricSyllable>> syllables = const {},
  }) : instrumentIds = _emptyList(instrumentIds)
           ? const []
           : List.unmodifiable(instrumentIds),
       passes = passes == null ? null : Set.unmodifiable(passes),
       beams = _emptyList(beams) ? const [] : List.unmodifiable(beams),
       ties = _emptyList(ties) ? const [] : List.unmodifiable(ties),
       tied = _emptyList(tied) ? const [] : List.unmodifiable(tied),
       slurs = _emptyList(slurs) ? const [] : List.unmodifiable(slurs),
       tuplets = _emptyList(tuplets) ? const [] : List.unmodifiable(tuplets),
       marks = _emptyList(marks) ? const [] : List.unmodifiable(marks),
       syllables = syllables.isEmpty
           ? const {}
           : Map.unmodifiable({
               for (final line in syllables.entries)
                 line.key: List<LyricSyllable>.unmodifiable(line.value),
             });

  // Reuse constant empty lists for parsed notes without probing lazy inputs.
  static bool _emptyList(Iterable<Object> items) =>
      items is List && items.isEmpty;
}

/// A non-fatal import limitation. Measure indices are zero-based.
typedef ScoreDiagnostic = ({String part, int measure, String feature});
