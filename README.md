# CantusKit · 咏谱

**One score, many voices.**

CantusKit is a client-side score engine for Flutter.
[cantus_core](packages/cantus_core) reads MusicXML and builds a performance
timeline in pure Dart. [cantus_flutter](packages/cantus_flutter) uses that
score and timeline to display responsive numbered notation and lyrics.

咏谱是面向 Flutter 的通用乐谱引擎。万有真原将用它开发独立的教会礼仪年歌本。
当前支持选声部、选段、反复、变速、简谱自适应排版、双指缩放、点击定位和歌词高亮。
五线谱绘制、平台音频和伴奏合成留在后续阶段。

## Package structure

- `cantus_core` owns MusicXML parsing, score data, voice selection and
  performance timing. It runs independently of Flutter.
- `cantus_flutter` groups views by notation. The [numbered notation module](packages/cantus_flutter/lib/src/jianpu/)
  contains layout, painting, gestures and highlighting. The package
  [entry point](packages/cantus_flutter/lib/cantus_flutter.dart) exports
  the public `Jianpu*` types. Staff notation and a lyrics-only view are
  planned for this package.
- A separate `cantus_playback` package is planned for synthesis and mixing.
  It will consume the same core timeline. The host app will connect the
  playback clock to the view.

## Try it locally

Use Dart 3.11 or newer within the 3.x series. Run from the repository root.

```sh
cd packages/cantus_core
dart pub get
dart format --output=none --set-exit-if-changed lib test example
dart analyze --fatal-infos
dart test
dart run example/main.dart
```

The [example](packages/cantus_core/example/main.dart) queries two original scores
without playing audio. The first has two voices per staff. The second has four
individual vocal parts and an organ. Its bass part is visible, the organ is
soloed, and the lyrics follow the soprano.

```text
320ms | pass 1 | S0_1 | 晨
5320ms | pass 2 | S0_1 | 晚
verse 2 | display PB | mix POrg | 晚
verse 1 | display PB | mix POrg | 晨
```

The [Advent entrance chant](testdata/advent-entrance/) is a regression fixture.
Run `dart test test/advent_entrance_test.dart` in the package to check the
melody and all four voices against the reference MIDI exports. The two PDFs
provide the reference notes and lyrics for the Flutter tests. Only tests
read the MIDI files.

## Flutter numbered notation

Add both local packages to the app's `pubspec.yaml`. These paths assume
the app and CantusKit are sibling directories.

```yaml
dependencies:
  cantus_core:
    path: ../CantusKit/packages/cantus_core
  cantus_flutter:
    path: ../CantusKit/packages/cantus_flutter
```

Run `flutter pub get` in the app and import the two public libraries.

```dart
import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
```

Create the controller once per score and performance plan. Use this widget
inside a bounded viewport.

```dart
// In a State with a CantusController, a ValueNotifier<Duration> named
// position, and a double scale initialized to 1.
JianpuView(
  score: control.score,
  voices: control.visibleVoices,
  lyricVoice: control.followVoice,
  scale: scale,
  onScaleChanged: (value) => setState(() => scale = value),
  timeline: control.timeline,
  position: position,
  onTap: (hit) {
    final target = hit.positionIn(control.timeline, near: position.value);
    if (target != null) position.value = target;
  },
)
```

Rebuild the view after changing the controller's selection. Each view
measures the visible music and syllables, wraps all voices together and
draws systems lazily. Pinching changes type size and line breaks. A long
measure wraps at shared beat groups when possible, then at individual
columns. The host owns the clock and disposes its notifier. The timeline
and position are optional for static reading.

- `JianpuLyricMode.automatic` shares lyrics only when all singing parts
  agree on text, verse, onset, extension and pass filters. Selecting a
  visible singing `lyricVoice` follows that voice under the whole group.
- `JianpuLyricMode.shared` uses the requested voice or the first visible
  voice with lyrics. `perVoice` keeps each voice's own lyrics. All modes
  retain every written verse of the displayed lyric source.
- `JianpuLayout` exposes system sizes, local hit rectangles and source
  IDs. `JianpuHit.positionIn` seeks to the source note's attack, including
  for a continuation dash. A verse missing from the plan returns null.
- Movable do uses the written key's relative major and octave 4 for degree
  one. The renderer supports traditional signatures up to seven sharps or
  flats, whole-semitone alterations, chords, rests, dots, duration lines,
  grouped beams and cross-system ties and slurs. Layout raises
  `UnsupportedError` for a note exceeding 4096 written quarter units or
  requiring extension marks spaced less than one tick apart. Microtonal
  spelling and complete MusicXML engraving are outside this version.

Run from the repository root to test and render the sample at 390, 820 and
1024 logical pixels. PNGs go to `packages/cantus_flutter/build/previews/`.
The export tool uses macOS fonts by default. Pass font paths with
`--dart-define=DIGITS=...` and `--dart-define=CJK=...` on other systems.

```sh
cd packages/cantus_flutter
flutter pub get
dart format --output=none --set-exit-if-changed lib test tool
flutter analyze --no-pub
flutter test --no-pub
flutter test --no-pub tool/render_advent.dart
flutter test --no-pub --dart-define=PER_VOICE=true tool/render_advent.dart
```

## Read once, query by position

```dart
import 'package:cantus_core/cantus_core.dart';

void inspect(String musicXml) {
  final score = readMusicXml(musicXml);
  final timeline = Timeline(score);
  for (final event in timeline.activeAt(const Duration(milliseconds: 320))) {
    final line = timeline.lyricLineOf(event);
    print('${event.note.id} / line $line / ${event.lyric}');
  }
}
```

- `Score` holds the written measures. Each `ScoreNote` has a stable ID, a
  `(part, staff, voice)` identity, integer start and length in measure-local ticks,
  spelled pitch or rest, and a map of lyric lines. Look up engraving details
  with `score.notation[note.id]` and instruments with `score.parts[note.voice.part]`.
- `readMusicXmlDocument(source)` also returns XML with missing note IDs filled
  in and duplicate lyric numbers resolved. Pass its `xml` to an external
  renderer and use its `score` for timing.
  Generated IDs use source part, measure and note order. Give notes explicit
  IDs if they must stay linked across edits.
- `measure.staffFor(voice)` includes inherited key, time, clef and transposition.
  `measure.soundingMidi(note)` returns sounding pitch in semitones, including
  fractional alterations. MIDI channel, bank and program keep MusicXML numbering.
- `score.columns(index, width, voices: control.visibleVoices)` returns shared
  horizontal anchors at onsets, beat groups and the bar end. It uses quarter
  boundaries when no meter is known. Insufficient width raises `ArgumentError`.
- `Timeline.visits` records each performed measure, including silent gaps.
  `visitAt` and `activeAt` use half-open intervals. Active notes include rests.
  During a melisma the note ID changes while `lyricSourceId` and
  `timeline.lyricLineOf(event)` identify the printed syllable.
- `Timeline.events` preserves each written note for highlighting.
  `Timeline.soundingNotes` gives each attack, sounding MIDI pitch and release.
  Adjacent notes in the same voice with matching pitch and active `tie`
  start and stop marks sound once. An unmatched stop starts a new attack.

## Voice controls

```dart
// For example/morning.musicxml
final control = CantusController(score);
final organ = score.voices.singleWhere((v) => v.part == 'POrg');
control.followVoice = score.voices.singleWhere((v) => v.part == 'PS');
control.setVisible(organ, false);
control.setSolo(organ, true);
control.setVolume(organ, 0.7);
final frame = control.at(Duration.zero);
```

`frame.visible`, `frame.audible` and `frame.lyrics` are independent selections.
The audible list is a mix preview of pitched events. Muting overrides solo,
multiple solos can coexist, and volumes use 0–1. Set `followVoice` to null for
all currently singing voices. The controller keeps the same timeline when
these settings change. The host supplies the absolute playback position.

## Performance plans

By default the timeline expands written repeats. It selects a sole lyric line
or the line numbered for the current pass. Use `Timeline(score, verse: '2')`
to fix one line while retaining the repeats. A supplied `PerformancePlan`
replaces written repeats. `PerformancePlan.verses(score, ['2', '1'])` takes two
linear trips through all written measures.

For finer control, sections use zero-based indices with an exclusive end.
This example plays a one-measure intro, three verses of measures 2–5, the
same refrain after each verse, then a one-measure outro.

```dart
final plan = PerformancePlan([
  const PerformanceSection(0, 1),
  for (final line in ['1', '3', '5']) ...[
    PerformanceSection(1, 5, verse: line),
    const PerformanceSection(5, 7, verse: 'R'),
  ],
  const PerformanceSection(7, 8),
]);
final control = CantusController(score, plan: plan);
```

A section's line takes precedence over the global verse. A missing fixed
line yields empty lyrics. `time-only` on a note or lyric still filters by
actual pass. Explicit routes count visits to each written measure. A jump or
change of selected verse clears open lyric extensions.

## MusicXML scope

Use trusted, uncompressed `score-partwise` XML. The parser targets a subset of
MusicXML 4.0 and expects matching measure counts and actual lengths across parts.

- Integer divisions, backup, forward, pitched notes, chords, rests, pickups,
  multiple staves and voices. Sequential division changes are supported.
- Title, creators, part names, instruments, MIDI settings, traditional keys,
  single-denominator meters (including `3+2/8`), clefs and transposition.
  Meter groups default to threes for compound meters and ones otherwise.
- Written type, dots, accidentals, stems, beams, tuplets, time modification,
  ties, slurs, dynamics, lyric syllables, elisions and extensions. A bare
  tied continuation inherits the active syllable. A slur alone does not
  imply a lyric extension.
- If lyric numbers repeat on a note, the first occurrence keeps its label.
  Duplicate rows get unused positive numbers in source order, skipping labels
  already present on the note. This emits a `duplicate-lyric-number` diagnostic.
- Positive quarter-note tempos from `sound` and simple metronome marks.
  MusicXML [sound offsets](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/sound/)
  override [direction offsets](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/offset/).
  Only direction offsets marked `sound="yes"` affect playback. Offsets must
  use integer divisions and stay within the measure.
- Whole and non-nested section repeats up to 16 passes, including paired
  first and second endings. The limits are 1,000,000 ticks per quarter,
  100,000 performed measures and 1,000,000 events.

Inspect `score.diagnostics` for recognized omissions such as ornaments,
articulations or instrument changes. Invalid semantic data raises
`FormatException`. Unsupported timing and navigation such as grace and cue notes,
nested repeats, complex endings, D.C./D.S., cross-division backups, and
mid-measure key, meter or clef changes raise `UnsupportedError`. This
subset does not validate the entire schema. Other markings can be ignored.
Compressed MXL, complete engraving and audio output are outside this phase.

See [AGENTS.md](AGENTS.md) for the architecture and development plan.
