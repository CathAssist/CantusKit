# 父亲啊父亲

项目方提供的单声部测试样谱。三份文件均保留原始内容。引擎只读取 [MusicXML](父亲啊父亲.musicxml)，[简谱 PDF](父亲啊父亲.pdf) 与 [MIDI](父亲啊父亲.mid) 仅用于开发验证。

## 参考数据

- G 大调，2/4 拍，四分音符每分钟 80 拍。首小节为半拍弱起，其后有 24 个完整小节。PDF 的小节编号不计弱起，XML 把弱起标为第 1 小节。
- 首音 B2 与 MIDI 音高 47 一致。简谱用 `JianpuStyle(octaveShift: 1)` 将首音显示为低音 3，与 PDF 对齐。五线谱保留源谱的高音谱号及原音区。调整简谱显示时不改动输入文件。
- 共 26 个和弦标记，PDF 第 5、11、16、21、23 小节在第二拍有标记。每个偏移 480 个 divisions，落在小节第二拍。该谱只有钢琴旋律，没有独立和声伴奏声部。
- 前 38 个音的两段歌词都写作 `number="1"`，导入后按顺序区分为两行。最后 24 个音共用第一行，从 PDF 第 16 小节第二拍的“你是我的父亲”开始。两遍按 `PerformancePlan.verses(score, ['1', '2'])` 演唱，第二遍在 60 秒从第二行的“你”切换到第一行的“你”。
- 原谱没有反复标记。MIDI 为单遍，62 个发声音符，末音松键后保留一拍休止，完整谱面时长 36.375 秒。XML 未标力度，核对时采用参考 MIDI 的力度 71 和钢琴音色。

## 验证

从仓库根目录运行。预览写入 `packages/cantus_flutter/build/previews/`，按屏幕宽度重新换行。简谱预览可加 `--dart-define=OCTAVE_SHIFT=0` 检查默认八度。

```sh
cd packages/cantus_core
dart test test/father_test.dart test/harmony_test.dart
cd ../cantus_flutter
flutter test --no-pub test/father_test.dart test/harmony_test.dart
flutter test --no-pub tool/render_father.dart
flutter test --no-pub --dart-define=STAFF=true tool/render_father.dart
cd ../cantus_playback
dart test test/father_test.dart
```

[核心测试](../../packages/cantus_core/test/father_test.dart)核对选段、尾句和定位。[展示测试](../../packages/cantus_flutter/test/father_test.dart)使用按 PDF 手工核对的逐小节简谱与和弦拍点，并检查两种谱式的文字命中位置。[播放测试](../../packages/cantus_playback/test/father_test.dart)将两遍演唱的采样帧分别换算到参考 MIDI 的 tick，核对音高、起音、松键、力度、音色和歌词切换。
