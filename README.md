# CantusKit · 咏谱

**One score, many voices.**

CantusKit is a client-side music notation engine in development for Flutter.
Its first package, [cantus_core](packages/cantus_core), turns a subset of MusicXML
into written notes, shared Jianpu layout anchors and a searchable lyric timeline.

CantusKit 面向多声部数字简谱与同步跟唱。当前版本提供纯 Dart 核心，可在 Flutter 项目中使用。两份原创样谱展示同谱表多声部，以及四部人声加独立管风琴伴奏。

## Try it locally

Use Dart 3.11 or newer within the 3.x series. Run from the repository root.

```sh
cd packages/cantus_core
dart pub get
dart analyze --fatal-infos
dart test
dart run example/main.dart
```

The example queries the same soprano note on consecutive passes.

```text
320ms | pass 1 | S0_1 | 晨
5320ms | pass 2 | S0_1 | 晚
```

## API

```dart
import 'package:cantus_core/cantus_core.dart';

void inspect(String musicXml) {
  final score = readMusicXml(musicXml);
  final anchors = score.columns(0, 400);
  final timeline = Timeline(score);
  for (final event in timeline.activeAt(const Duration(milliseconds: 320))) {
    if (event.measure == 0) {
      print('${event.note.id} at x=${anchors[event.note.start]} ${event.lyric}');
    }
  }
}
```

## Scope

- Read uncompressed partwise scores with integer divisions, pitched notes,
  chords, rests, multiple staves or voices, and aligned measures.
- Query shared horizontal anchors, including quarter boundaries for sustain dashes.
  Provide a width large enough for the minimum gap between columns.
- Follow measure-start sound tempos and a whole-score repeat (up to 16 passes).
  Select a fixed lyric line with `Timeline(score, verse: '2')`. Typed lyric
  extensions and `time-only` are supported. Active events include rests.
- This early subset does not implement arbitrary MusicXML playback, ties,
  ornaments, alternate endings, mid-measure tempo changes or compressed MXL.
  Some unsupported markings may be ignored. Use trusted scores.
- Flutter painting, movable-do conversion, audio synthesis and staff notation
  are planned. The example queries timing without playing audio.

See [AGENTS.md](AGENTS.md) for architecture and development guidance.
