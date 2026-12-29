# CantusKit · 咏谱

**One score, many voices.**

[在线体验 · Web demo](https://cathassist.github.io/CantusKit/) · [发布记录 · Releases](https://github.com/CathAssist/CantusKit/releases) · [使用说明](demo/README.md)

CantusKit is a client-side score engine for Flutter.
[cantus_core](packages/cantus_core) reads MusicXML and compressed MXL files and builds a performance
timeline in pure Dart. [cantus_flutter](packages/cantus_flutter) uses that
score and timeline to display responsive numbered and staff notation with lyrics.
[cantus_playback](packages/cantus_playback) synthesizes accompaniment locally
and exposes the playback position for highlighting.

咏谱是面向 Flutter 的通用乐谱引擎。万有真原将用它开发独立的教会礼仪年歌本。
当前支持选声部、选段、反复、变速、简谱和五线谱自适应排版、和弦标记、双指缩放、点击定位、播放游标、自动滚动和歌词高亮。
本地伴奏支持播放、暂停、定位、倍速、移调、随谱节拍器、声部混音和 WAV 导出。
可选的 [cantus_pdf](packages/cantus_pdf/) 支持简谱和五线谱矢量 PDF 导出，Android 8+ 和 iOS 可直接使用系统中文字体。

[批量验收工具](tool/mxl_audit/README.md) 可在本地检查 MXL 与 MusicXML，按清单核对歌词、节拍及演奏路线，生成逐曲、逐项和逐小节 CSV。

## Interactive demo

网页版内置五份乐谱，默认打开《上主自会照料》。点击播放后，可以切换简谱和五线谱、选择段落、单听某个声部，或跟随高亮歌词练唱。导出菜单支持 WAV、A4 乐谱 PDF 和打印。

拖入 MusicXML 或 MXL 文件即可在浏览器中读谱，本地文件不会上传。也可以点击「从链接导入」粘贴乐谱直链，跨站读取需要来源服务器允许跨域访问。

GitHub Pages 随 `main` 分支自动更新。要复现当前发布版，请检出 [v0.1.3](https://github.com/CathAssist/CantusKit/releases/tag/v0.1.3) 的源码。各 Dart / Flutter 包均使用仓库内的本地路径依赖。

### Run the demo locally

Run the [Flutter demo](demo/) on Windows, macOS, Linux or the web with
Flutter 3.47+ and Dart 3.13+. See the [platform setup](demo/README.md#运行).
All platforms stream a single local stereo mix through `CantusPlayer`. Score
highlighting follows consumed frames. The demo uses Web Audio in browsers,
Audio Unit on macOS and miniaudio on Windows and Linux. The 128 MiB WAV
limit applies only to export.

```sh
cd demo
flutter pub get
flutter run -d windows   # or -d macos / -d linux on the corresponding host
# Web
flutter run -d chrome --release --no-web-resources-cdn
```

To distribute the macOS demo, run [`tool/package_demo_macos.sh`](tool/package_demo_macos.sh)
from the repository root after [one-time signing and Keychain setup](demo/README.md#macos-签名安装包).
It signs and notarizes both the app and the drag-and-drop DMG, then verifies the
mounted image and writes the DMG and SHA-256 file to `build/demo-macos/`.

## Package structure

- `cantus_core` owns MusicXML parsing, score data, voice selection and
  performance timing. It runs independently of Flutter.
- `cantus_flutter` exports [numbered notation](packages/cantus_flutter/lib/src/jianpu/),
  [staff notation](packages/cantus_flutter/lib/src/staff/), `ScoreSystem`, `HarmonyLabel` and `ScoreHit` from
  [one library](packages/cantus_flutter/lib/cantus_flutter.dart). The
  [shared code](packages/cantus_flutter/lib/src/shared/) handles titles,
  text measurement and painting, aligned columns, line breaks, lyrics,
  written links, gestures, hit testing and the playback overlay.
- `cantus_playback` depends on the same core timeline and runs independently
  of the view. The host app connects its frame clock to the score.
- [`cantus_pdf`](packages/cantus_pdf/) exports A4 scores with vector paths
  and embedded music glyphs. Android 8+ and iOS use system outlines for
  Chinese. Only the desktop and Web demo bundles a Chinese font subset.

## Delivery checks

GitHub Actions runs `tool/verify.sh` and builds only the Web demo. Pushes to
`main` also deploy it to GitHub Pages. Run native builds locally as needed.

Run `tool/verify.sh` from the repository root with Flutter, Dart and Python 3 on PATH.
It tests the packaging tools without signing credentials, checks all four
packages and the demo, runs the [offline Flutter host](tool/acceptance/)
with a controlled PCM sink and benchmarks a 1,024-measure score. Once the
SDK and dependencies are cached, use `PUB_OFFLINE=1 tool/verify.sh`.

Build the host with `tool/package.sh android`, `tool/package.sh ios` or
`tool/package.sh macos` on a supported build machine. Each command checks
the packaged MusicXML, Bravura, license, native asset mappings and exported
audio functions. The [delivery guide](tool/acceptance/README.md) covers
the Linux AOT check, measurements and device tests.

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
melody and all four voices against the reference MIDI exports. Two numbered
PDFs and a four-part staff PDF provide the reference notes and lyrics for
Flutter tests. The app only needs the MusicXML score.

[Four OpenScore originals](testdata/grace/) exercise grace groups and
mid-measure clef changes. Run `test/grace_test.dart` in each package to check
timing, voice alignment, layout, hit testing and synthesized attacks.

[父亲啊父亲](testdata/father/) exercises a half-beat pickup, 26 chord symbols
and two verses with a common ending that starts mid-measure. Each package has
a `test/father_test.dart`. The reference MIDI plays one pass. The two-verse
tests explicitly request `PerformancePlan.verses(score, ['1', '2'])`.

[福音前欢呼阿肋路亚](testdata/alleluia/) has four parts in 6/8. The
`test/alleluia_test.dart` suites check the Chinese composer credit, all
102 MIDI attacks and the last two syllables. Each syllable stays highlighted
across two notes, including the two separate F4 attacks at the end.

[梦开始的地方](testdata/dream/) is a 33-bar melody in C major. The
`test/dream_test.dart` suites check the songwriter credits, 108 MIDI attacks
and lyric timing. In bar 2 the two 想 characters have separate lyric anchors.
A tie across bars 24–25 keeps 徨 highlighted through both written notes
with a single E4 attack.

[坚定信心吧，我已经战胜了世界](testdata/victory/) uses two voices per
part across 122 bars. The `test/victory_test.dart` suites cover staggered
lyrics, the change to E-flat major and the transition to 6/8. The fixture
notes list differences from the MIDI performance and commands for rendering
selected bars at three screen widths.

## Flutter score views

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

Both views accept an optional `layoutErrorBuilder: (context, error) => ...`.
It can show a fallback when layout throws `UnsupportedError`, for example
when a staff column cannot fit. The view retries when the layout inputs
change. Without a builder, the error propagates as usual. Direct calls to
`buildSystems` and PDF export still propagate layout errors.

For vector export, implement `ScoreCanvas` and call
`JianpuSystemPainter.draw` or `StaffSystemPainter.draw` on each measured
system. Coordinates are logical pixels from the upper left. Replay
`ScorePath` with its original curves and consume each laid-out text painter
synchronously. The [PDF canvas](packages/cantus_pdf/lib/src/pdf_canvas.dart) uses
the same positions. The host handles saving, sharing or printing the bytes.

Keep the same score and style objects across rebuilds. The viewport keeps
the two most recent layouts for each live score and reuses static vector
drawings for up to 32 systems (approximately 4 MiB). Playback selection
and scrolling stay local to each view. A font change or memory pressure
clears the shared caches. For repeated passages without cross-note links,
the view measures each distinct pattern and defers drawing and hit targets
until a system is requested. It still breaks lines across the whole score.

Both views place the credits at the right with the lines left-aligned.
Chinese headers put 作词 (作詞) before 作曲 and label the names using the
MusicXML creator types. Other locales keep the original creator text and order.

### Playback and scrolling

Both views tint the current measure and draw a vertical cursor behind the
visible voices. `Timeline.writtenPositionAt(position)` returns the written
measure index and fractional tick, including through rests, gaps and tempo
changes. It returns null outside the performance. The cursor follows this
grid while the note and lyric highlights follow the actual performed events,
including grace notes. Set `JianpuStyle.playhead` or `StaffStyle.playhead` to
change the tint. The `highlight` color controls the active notes and lyrics.

Both views default to `followPlayback: true`. At a measure or line change,
the view scrolls only if the playing system needs to be brought into view.
For a system taller than the viewport it shows the top first. Set
`followPlayback: false` to browse freely while keeping the cursor and
highlights. Re-enabling it reveals the current system.

### Chord symbols

Both views show chord symbols from visible parts and staves by default.
Use `JianpuStyle(showHarmonies: false)` or `StaffStyle(showHarmonies: false)`
to omit them and reclaim their layout space. `ScoreSystem.harmonies` lists
each printed label with measure index, tick, text and system-local rectangle.
The layout reserves space before wrapping, even for changes during held notes.
Matching symbols at the same tick share one label. Distinct symbols stack
above the group. A symbol that cannot fit even on its own scales down without
changing the note or lyric size. The bundled Bravura font supplies missing
accidentals. Chord diagrams and automatic accompaniment are outside the
renderer’s scope.

### Lyrics in both notations

`JianpuView`, `StaffView` and their layouts accept the same `lyricMode` and
`lyricVoice`. PDF export uses the chosen mode and the controller's follow voice.

- `JianpuLyricMode.automatic` (default) shares lyrics when all visible singing
  voices agree on text, verse, onset, extension and pass filters. Grace notes
  at the same tick count as distinct onsets. Selecting a visible singing
  `lyricVoice` follows that voice under the whole group.
- `JianpuLyricMode.shared` uses the requested voice or the first visible
  voice with lyrics. `perVoice` keeps each voice's own lyrics. All modes
  retain every written verse of the displayed lyric source.

Shared lyrics appear below the last staff, aligned to the source voice
even when the other voices enter at different times. Both layouts expose
the resolved `lyricVoice`, or null for separate or absent lyrics.

### Numbered notation

- `JianpuLayout` exposes system sizes, local hit rectangles and source
  IDs. `JianpuHit.positionIn` seeks to the source note's attack, including
  for a continuation dash. A verse missing from the plan returns null.
- Movable do defaults to the written key's relative major and octave 4 for degree
  one. `JianpuStyle(octaveShift: 1)` raises the printed octave by one for
  父亲啊父亲. The shift defaults to zero and accepts −9 through 9. It leaves
  rests, continuation dashes, staff notation and sounding pitches untouched.
- The renderer supports traditional signatures up to seven sharps or
  flats, whole-semitone alterations, chords, rests, dots, duration lines,
  grouped beams and cross-system ties and slurs. Layout raises
  `UnsupportedError` for a note exceeding 4096 written quarter units or
  requiring extension marks spaced less than one tick apart. Microtonal
  spelling and complete MusicXML engraving are outside this version.

### Staff notation

Use the same controller, position notifier and scale when switching views.
The following tap handler also works with `JianpuView`. During playback,
seek the player as shown in [Local accompaniment](#local-accompaniment).

```dart
void selectNote(ScoreHit hit) {
  final target = hit.positionIn(control.timeline, near: position.value);
  if (target != null) position.value = target;
}

StaffView(
  score: control.score,
  voices: control.visibleVoices,
  lyricVoice: control.followVoice,
  timeline: control.timeline,
  position: position,
  scale: scale,
  onScaleChanged: (value) => setState(() => scale = value),
  onTap: selectNote,
)
```

- Pass `{control.score.voices.first}` for a single melody or select any
  subset of voices. Each visible voice gets a rehearsal staff even when
  multiple voices share a source staff. Chord tones
  on one stem have separate IDs and touch targets. Changing the selection
  leaves the audio mix untouched.
- `StaffStyle.space` sets the staff line spacing in logical pixels.
  `StaffLayout` returns measured systems. `StaffSystemPainter` paints one
  static system. Each `StaffHit` points to a written lyric or a `StaffSymbol`
  with position in half-spaces above the bottom line, duration type, dots,
  printed accidental, stem direction and beam membership. A newly mounted
  view reveals the current measure even when automatic scrolling is off.
- The renderer uses written pitches, G, F and C clefs (G on line 2 by
  default), traditional keys up to seven sharps or flats, numeric meters,
  ledger lines, rests, breve through 256th notes, up to four dots, repeat
  bars, ties, slurs and explicit lyric extensions. It respects explicit
  stems and beams and infers missing groups from meter. Signature changes
  at bar boundaries start a new system. An inline clef applies from its
  written tick and carries over to subsequent fragments and measures.
  Microtones, unsupported clefs or durations, and an
  indivisible column wider than the available space raise `UnsupportedError`.
  Multiple voices overlaid on one staff and detailed expression marks
  are outside this version.
- Flutter bundles the original [Bravura](https://github.com/steinbergmedia/bravura)
  music font (889,228 bytes) and its [SIL Open Font License](packages/cantus_flutter/assets/bravura/OFL.txt).
  No host registration or network fetch is needed. The desktop
  [Verovio](https://github.com/rism-digital/verovio) evaluation preserved the
  sample's note IDs after reflow, but left the unmarked eighths as separate
  flags. The shipped view uses Flutter drawing so both notations can share
  the same layout and interactions without a native engraving dependency.

### Render the samples

Run from the repository root to test and render the samples at 390, 820 and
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
flutter test --no-pub --dart-define=STAFF=true tool/render_advent.dart
flutter test --no-pub tool/render_father.dart
flutter test --no-pub --dart-define=STAFF=true tool/render_father.dart
flutter test --no-pub tool/render_alleluia.dart
flutter test --no-pub --dart-define=STAFF=true tool/render_alleluia.dart
flutter test --no-pub tool/render_dream.dart
flutter test --no-pub --dart-define=STAFF=true tool/render_dream.dart
```

## Local accompaniment

Hosts that provide their own audio output can import
`package:cantus_playback/cantus_synthesis.dart` for the instruments,
`CantusRenderer`, `PcmReader` and `renderWave` without native device bindings.
The `cantus_playback.dart` entry point also exports these APIs and supports
`CantusPlayer` on the web with a host-supplied `AudioOutput` factory.
See the [Web Audio implementation](demo/lib/web_output.dart).

Add `cantus_playback` from `../CantusKit/packages/cantus_playback` to the app.
The app supplies one controller to the view and renderer. Load audio before
pressing play when possible. This moves cold device initialization off the
UI isolate.

```dart
import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_playback/cantus_playback.dart';

Future<CantusPlayer> preparePlayer(CantusController control) async {
  final renderer = CantusRenderer(control, masterGain: 0.5);
  final player = CantusPlayer(renderer);
  await player.prepare();
  return player;
}
```

Subscribe to `player.positions` and send each value to the view's existing
`ValueNotifier<Duration>`. Handle asynchronous output errors on this stream
and synchronous errors when starting playback. The host owns the audio
session, focus, interruptions and lifecycle.

```dart
final subscription = player.positions.listen(
  (value) => position.value = value,
  onError: (Object error) => debugPrint('Audio output failed: $error'),
);
player.play();
// From the view's onTap callback:
final target = hit.positionIn(control.timeline, near: player.position);
if (target != null) player.seek(target);
```

- Pause with `player.pause()`, resume with `player.play()`, and return to
  the start with `player.stop()`. Cancel the subscription and call
  `player.dispose()` and `position.dispose()` when leaving the view.
- `player.configure(speed: 0.8, transpose: 2)` changes tempo and pitch
  independently, preserving the original score position. Speed is 0.25–4.
  Transposition adds integer semitones to the sounding pitch. The result
  must be in the MIDI range 0–127. Seeking into a held tone restores its
  phase and envelope. Seeking or reconfiguring starts a fresh room tail.
- Use the controller's mute, solo and volume settings while playing.
  `player.configure(masterGain: .5)` updates the next block for all voices
  and the click. `player.configure(ambience: .42)` changes reverb while
  preserving score position. Both values range from 0 to 1.
  The built-in Android output queues up to 320 ms of PCM to cover burst
  reads. Web outputs queue up to 500 ms and other outputs up to 100 ms.
  Only consumed frames advance the score position.
  A hidden voice can still sound and a muted voice can still supply lyrics.
  The engine plays the parts written in the score.
- Enable the metronome with `player.configure(metronomeGain: .6)`. Set the
  gain to zero to turn it off (the default). The range is 0–1. Changing only
  this gain updates the next block without restarting playback. Downbeats
  have a higher, louder click. Pulses follow the performance plan, meter,
  tempo, speed and seeks. They bypass voice controls, pitch changes and
  reverb, and follow the master gain. They add no notes or extra time.
- `CantusRenderer(control, metronomeGain: .6)` also works with the portable
  synthesis entry point. Open readers share the renderer's live
  `metronomeGain`. `renderWave` includes the selected gain. For a clean export
  use `renderWave(renderer.withSettings(metronomeGain: 0))`. The demo keeps
  its practice click in the preview only.
- The playback library provides two offline tones, piano (1) and sampled
  choir (53, Choir Aahs). Hosts can supply their own instruments, as the
  [acceptance app](tool/acceptance/lib/accompaniment.dart) does for organ.
  Enumerate `BuiltInTone.values` or look up a one-based MusicXML program
  with `BuiltInTone.fromProgram`. Unknown programs default to piano.
  Local `SampleInstrument` patches or custom `PlaybackInstrument` entries in
  `InstrumentBank(programs: ...)` override built-ins.
- The choir uses 15 stereo pairs from MuseScore General 0.2.1, bank 0,
  zero-based preset 52. It plays the original 32 kHz samples with cubic
  interpolation, pitch correction, sustain loops and an exponential release.
  `SampledChoir.render` supplies mono to custom callers. The renderer uses
  both channels. The player preserves the timeline end even during release.
  Each pair is decoded on first use and shared within its Dart isolate
  (about 4.53 MiB of PCM for all pairs, separate from the renderer cache).
  No SoundFont player, network or runtime file loading is required.
  Keep the [sample notices](packages/cantus_playback/NOTICES) with distributions.
  To rebuild the embedded data, extract
  [the Debian SoundFont package](https://deb.debian.org/debian/pool/main/m/musescore-general-soundfont/musescore-general-soundfont_0.2.1-1_all.deb)
  and run `python3 packages/cantus_playback/tool/extract_choir.py /path/to/MuseScore_General_Full.sf3`
  with FFmpeg installed.
- Set per-voice overrides with `CantusRenderer(programs: ...)`. For example,
  `player.configure(programs: {...player.programs, lead: BuiltInTone.choir.program})`
  changes the lead while preserving the playhead and other voices.
  Both `configure` and `renderer.withSettings` replace the override map when
  supplied. Omit it to keep the selection or pass `const {}` to follow the score.
  The first instrument ID, volume, pan, numeric dynamics and simple dynamic
  marks are supported. The renderer does not implement the full GM library.
- Each renderer reuses up to 16 MiB of synthesized tone samples in 1,024-frame
  pages. The cache grows on demand. Custom patches always receive the
  requested range. Gain, attack, release, pan and room reflections are
  applied at read time. Each reader has its own room state.
- Native device output uses Audio Unit on macOS/iOS, AAudio on
  Android 8.0 or newer, and miniaudio on Windows/Linux. Dart build hooks
  compile the bundled sources with the platform toolchain (C++14 on
  Windows/Linux, C11 elsewhere). No runner changes or separate miniaudio
  download are needed. See [third-party notices](packages/cantus_playback/NOTICES).
  Hosts can also implement `AudioOutput`. The clock counts frames pulled by
  the device. Silence caused by starvation does not advance the score.
  At a note or measure boundary, `positionAt` restores the original score
  time so the highlighted syllable changes on the scheduled frame.
  Hardware and Bluetooth latency require separate measurement.

Run the following in the repository root. Tests and WAVE export work without
opening the audio device. The export tool reads only the MusicXML and writes
48 kHz, 16-bit stereo to `packages/cantus_playback/build/previews/`.

```sh
cd packages/cantus_playback
dart pub get
dart format --output=none --set-exit-if-changed hook lib test tool
dart analyze --fatal-infos
dart test
dart run tool/render_advent.dart
```

On a supported host run `dart test test/device_output.dart` to exercise
native buffer starvation and recovery with silent samples at 44.1 and
48 kHz. On Linux, you can use an ALSA null device for this test.
Run `dart run tool/play_advent.dart --check` for a
silent device-clock check. Use `--solo` to hear the melody or no arguments
for all four voices. For another score, stream an export with
`await renderWave(renderer).pipe(File('score.wav').openWrite())` using
`dart:io`. Live playback and export share the same PCM reader.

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
- Use `readMusicXmlBytes(bytes)` for a `List<int>` from a file, HTTP response
  or cache. It recognizes UTF-8 XML and compressed MXL by content.
  `readMusicXmlDocumentBytes(bytes)` also returns normalized XML. Both
  support the same `defaultTempo` as the string APIs. Keep file access,
  downloads, authentication and caching in the host.
- `readMusicXmlDocument(source)` also returns XML with missing note IDs filled
  in and duplicate lyric numbers resolved. Pass its `xml` to an external
  renderer and use its `score` for timing.
  Generated IDs use source part, measure and note order. Give notes explicit
  IDs if they must stay linked across edits.
- `measure.staffFor(voice)` returns the initial key, time, clef and transposition.
  `measure.clefChanges` stores later changes by staff in tick order.
  `measure.staffAt(voice, tick)` includes changes at that tick. Clefs affect
  staff positions only. Sounding pitch and Jianpu degrees are unchanged.
  `measure.soundingMidi(note)` returns sounding pitch in semitones, including
  fractional alterations. MIDI channel, bank and program keep MusicXML numbering.
- `score.columns(index, width, voices: control.visibleVoices)` returns shared
  horizontal anchors at onsets, chord symbols, beat groups and the bar end.
  Pass `includeHarmonies: false` to skip chord-only anchors. It uses quarter
  boundaries when no meter is known. Explicit free time omits beat anchors.
  Insufficient width raises `ArgumentError`.
  Use `score.columnTicks(index, voices: control.visibleVoices)` for just the
  sorted, distinct ticks, including zero and the bar end. It accepts the same
  `includeHarmonies` option and skips computing horizontal positions.
- `Timeline.visits` records each performed measure, including silent gaps.
  `timeline.visitIndexAt(position)` gives the zero-based index into that
  performance order. Each repeat has its own index. The result is null
  outside the half-open interval `[Duration.zero, timeline.duration)`.
  `visitAt` and `activeAt` use half-open intervals. Active notes include rests.
  During a melisma the note ID changes while `lyricSourceId` and
  `timeline.lyricLineOf(event)` identify the printed syllable.
- `timeline.beats` lazily yields one `Beat` per performed beat group with
  its `visit`, written `tick`, absolute `start` and `downbeat` flag. The first
  staff with a meter supplies the grouping for each bar. Without one, pulses
  fall on quarter notes. For example, 6/8 has two dotted-quarter beats,
  and 2+3/8 has a two-eighth group followed by a three-eighth group.
  A short opening measure marked `implicit="yes"` or numbered `0` aligns
  to the end of its nominal bar on every visit. A partial beat before the
  first pulse is silent. Limits are 4,096 groups per bar and one million
  pulses per performance. When any staff has `StaffAttributes.freeTime`,
  `Measure.freeTime` silences the shared metronome for that measure. Pulses
  resume on the next metered visit, including a return to the opening.
  For manually constructed scores choose enough
  ticks per quarter to represent the meter's denominator exactly. Otherwise
  beat enumeration and column layout throw `ArgumentError`. MusicXML imports
  select a suitable resolution automatically.
- `timeline.eventsInMeasure(index)` yields the events for all visits to one
  zero-based written measure in performance order. It returns an empty
  iterable for a skipped measure. Both views use these ranges for taps.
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

For D.C. al Fine without repeat barlines, `Score.daCapoFine` is the zero-based index of the last
measure to sing on return. The default route sings the whole score once,
returns to the beginning and stops at Fine. One additional convention
supports responsorial singing. When the opening through Fine has no
multi-line lyrics and every following measure is explicitly in free time,
matching multi-line verse labels in the free section supply
`Score.daCapoVerses` in printed order (up to 16). The route sings the opening,
then each verse followed by the opening through Fine. For example, Fine in
bar 3 and four verses in bars 4–5 give 23 visits to five written bars.
A fixed `verse` selects one recitation between two refrains. An explicit
`PerformancePlan` takes precedence over this convention and the jump.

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

A section's line takes precedence over the global verse. Explicit routes
count visits to each written measure. A jump or change of selected verse
clears open lyric extensions. `time-only` still filters by actual pass.

For a fixed verse, a missing line normally yields empty lyrics. For each
voice, the last multi-line note identifies the verses that can share an
ending. Once the other lines have finished, including their extension stops,
the remaining lyrics on the first printed line serve all of those verses.
Row order follows `score.lyricLines`. This works within a bar and on
partial routes. The visit keeps the requested verse,
while `lyricLineOf` returns the actual printed line for highlighting and taps.
Set `reuseSharedEndings: false` on `Timeline` or `CantusController` for strict
fixed-line selection.

## MusicXML scope

Use trusted UTF-8 `score-partwise` XML, either plain or inside an MXL file. The parser targets a subset of
MusicXML 4.0 and expects matching measure counts and actual lengths across parts.

- For [MXL](https://www.w3.org/2021/06/musicxml40/tutorial/compressed-mxl-files/),
  the byte readers open `META-INF/container.xml` (up to 256 KiB) and the
  first `rootfile` in memory. Only unencrypted stored or Deflate entries
  are supported for these two files. The archive is limited to 256 entries
  and 32 MiB total declared uncompressed size. Decoding checks the actual
  size and CRC of both files. Other attachments are left compressed.
- Integer divisions, backup, forward, pitched notes, chords, rests, pickups,
  multiple staves and voices. Sequential division changes are supported.
- Title, creators, part names, instruments, MIDI settings, traditional keys,
  single-denominator meters (including `3+2/8`), clefs and transposition.
  Meter groups default to threes for compound meters and ones otherwise.
- `<time><senza-misura/></time>` clears the previous meter and stays in
  effect until the next time signature. Playback uses the written durations
  and tempo. A whole phrase on one note highlights as a single lyric.
  Reciting phrases start under the attack and share a left edge across
  verses. They use the held span, including common lyric extensions, before
  wrapping. Short syllables remain centred on their notes.
  Both views show `Senza misura` at the change, preserve explicit beams and
  skip automatic beat grouping. Custom free-time symbols produce a
  `senza-misura-symbol` diagnostic.
- Pitched [grace notes](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/grace/)
  have `NoteNotation.grace`, their own IDs and zero written length. Both
  views place smaller targets before the principal column. The staff view
  also draws the optional slash. Missing grace types default to eighths.
  Unsupported grace types use the same fallback with a `grace-type` diagnostic.
- Grace groups divide borrowed time equally between attacks. Chord tones
  sound together. The group honors `steal-time-previous` and
  `steal-time-following` percentages within one voice and measure.
  Without percentages, it takes up to 60 ms per attack and at most 25% of the
  following note (or the previous note for a trailing group). A front grace
  with no lyric can highlight its principal syllable. Tapping that syllable
  starts at the first leading grace. Tapping a notehead starts at its own
  attack. Grace chords inherit the syllable on the root only.
  Other voices and measure boundaries keep their times. Conflicting percentages, missing donors, or
  insufficient time for positive durations are rejected when building the timeline.
- Written type, dots, accidentals, stems, beams, tuplets, time modification,
  ties, slurs, dynamics, lyric syllables, elisions and extensions. A bare
  tied continuation inherits the active syllable. A slur alone does not
  imply a lyric extension.
- `Measure.harmonies` stores [MusicXML chord symbols](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/harmony/)
  by part, optional staff and measure-local tick. Integer offsets use the
  current divisions and must fall inside the bar. Common root-based chord
  kinds, custom suffixes, whole-semitone accidentals up to double flats or
  sharps, slash bass and no-chord labels are supported. Hidden symbols are
  skipped. Functional analysis, stacked roots in one element and printed
  degree edits produce a `harmony` diagnostic. These marks never add attacks.
- If lyric numbers repeat on a note, the first occurrence keeps its label.
  Duplicate rows get unused positive numbers in source order, skipping labels
  already present on the note. This emits a `duplicate-lyric-number` diagnostic.
- Positive quarter-note tempos from `sound` and simple metronome marks.
  MusicXML [sound offsets](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/sound/)
  override [direction offsets](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/offset/).
  Only direction offsets marked `sound="yes"` affect playback. Offsets must
  use integer divisions and stay within the measure.
- `Measure.rightBarline` stores explicit `regular`, `light-light` and
  `light-heavy` strokes. The default location is right. A left mark closes
  the previous bar, including at a line break. Matching parts share a rule.
  Conflicts keep the first supported style with a `conflicting-bar-style`
  diagnostic. Unsupported styles or positions (middle or before the first
  bar) emit `bar-style`. Repeat signs take precedence over printed strokes.
- Whole and non-nested section repeats up to 16 passes, including paired
  first and second endings. Both views and PDF draw one bracket per
  system segment. Only the start carries a number. A `stop` has a closing
  hook and a `discontinue` leaves the right edge open
  (`Measure.endingDiscontinued`). A start hidden with `print-object="no"`
  on every marking part suppresses the bracket (`Measure.hideEnding`)
  without changing the route. The limits are 1,000,000 ticks per quarter,
  100,000 performed measures and 1,000,000 events.
- One final D.C. paired with a preceding Fine. Use `<sound dacapo="yes"/>`
  and `<sound fine="yes"/>` at measure ends, directly or inside directions.
  Standalone words such as `D.C.`, `Da Capo al Fine` and `Fine.` can mark
  the corresponding bars. Matching directions on different parts coalesce.
  Both views print one mark per boundary, even on split measures.
- `Score.jumpRoute` describes one named D.S. al Fine, D.S. al Coda or
  D.C. al Coda, or a return with simple repeats. Use matching
  [sound attributes](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/sound/)
  for `segno` and `dalsegno`, or `tocoda` and `coda`. Destinations are at
  bar starts. Jump commands and `fine="yes"` are at bar ends. The jump
  closes the last bar before the Coda, or the last written bar for Fine.
  On return, play through Fine or To Coda once, then stop or play the tail.
  The views label destinations as Segno and Coda. See the
  [four-bar fixture](testdata/support/navigation.musicxml) for 1–3, 1–2, 4.
  Repeats must finish before the jump bar and stay within a single section.
  A repeat traversed on return requires explicit
  [after-jump](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/repeat/)
  on its backward barline. Use `yes` to repeat again and `no` for one pass.
  A backward repeat at Fine or To Coda must use `no` to avoid competing
  jumps on return. These routes count actual visits per bar for lyric and time-only selection.
- `Measure.words` retains ordinary `direction-type/words` with printed offsets,
  part, staff and voice. Formatted words in one direction-type are read
  together. Out-of-bar labels are skipped with a `words-offset` diagnostic.
  Both views and PDF place them above the system,
  coalescing identical text at the same tick. They do not synthesize
  articulations, pauses, tempo ramps or dynamic changes. A wedge still
  produces a diagnostic. Explicit numeric tempo changes remain discrete.
- Both views and PDF render visible `staccato`, `accent`, `tenuto` and empty
  or comma `breath-mark` articulations. A tenuto line appears above the note
  by default or below it for `placement="below"`. Identical marks on a chord
  print once. Staccato halves the sounding duration of the
  released segment in `Timeline.soundingNotes`, preserving outgoing ties.
  Accent scales attack velocity by 1.25, capped at 127. Neither changes
  `Timeline.events`, lyric boundaries or the next onset. Tenuto and breath
  marks have no audio effect.

Both numbered and staff notation, including PDF export, draw note and rest
marks from `NoteNotation.marks`. Supported fermatas are normal (including an
empty element), angled, square, double-angled and double-square, upright or
inverted. Supported ornaments are trill marks, turns, inverted turns, mordents
and inverted mordents with above/below placement. Single-note
[`tremolo`](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/tremolo/)
with one to three strokes prints on an unflagged staff stem when possible,
otherwise in the symbol stack. These ornaments and fermatas are visual only.
They do not add notes or change timing. `JianpuSystem.hasNoteMarks` indicates
when a numbered row uses the music font. To regenerate the print glyphs alone,
run `python3 packages/cantus_pdf/tool/pdf_fonts.py --music-only` with fonttools
4.69.1.

Inspect `score.diagnostics` for recognized omissions such as complex ornaments,
other articulations, double or unmeasured tremolos and instrument changes.
Invalid semantic data raises
`FormatException`. Unsupported timing and navigation such as grace `make-time`, cue notes,
nested repeats, complex endings, returns combined with endings, multiple
backward jumps, ambiguous targets, cross-division backups, and
mid-measure key, meter or transposition changes raise `UnsupportedError`. This
subset does not validate the entire schema. Other markings can be ignored.
MXL export, complete engraving and MIDI export are outside this phase.

See [AGENTS.md](AGENTS.md) for the architecture and development plan.
