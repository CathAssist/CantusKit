# 梦开始的地方

这份单声部样谱为 C 大调、4/4 拍，每分钟 125 个四分音符。全曲 33 小节，时长 63.36 秒。

引擎读取 [MusicXML](梦开始的地方.musicxml)。原文件把“林育如 作词”写入作曲字段，遗漏了作曲者。根据[简谱 PDF](梦开始的地方.pdf) 将署名分为作词人林育如（`lyricist`）和作曲人张宗德（`composer`）。其余内容保持原样。[MIDI](梦开始的地方.mid) 和 PDF 只用于核对。

## 回归验证

- [核心测试](../../packages/cantus_core/test/dream_test.dart)检查署名、调拍和时间轴。109 个有音高的书面音符中有一对跨小节延音，合计 108 次起音，另有 12 个休止符。
- [展示测试](../../packages/cantus_flutter/test/dream_test.dart)逐小节核对简谱和歌词，在两种谱式下检查中文署名、点按定位和高亮。五线谱还检查第 14 小节的升 C 和第 15 小节的还原记号。
- [播放测试](../../packages/cantus_playback/test/dream_test.dart)对照 MIDI 的音高、起止拍点、钢琴音色和力度，并检查原速与 1.25 倍速的歌词切换。MusicXML 未指定力度，测试按 MIDI 取 71。MIDI 每拍 479999 微秒，比谱面短 1 微秒，曲末相差 132 微秒。

| 位置 | 预期表现 |
| --- | --- |
| 第 2 小节 | 两个“想”分别在 2.64 秒和 3.12 秒起唱，各自高亮。 |
| 第 24 至 25 小节 | “徨”从 45.84 秒持续到 47.52 秒。46.08 秒音符高亮移到下一小节，歌词仍指向第 24 小节，E4 只起音一次。 |
| 第 25 小节 | 47.52 秒进入八分休止，歌词高亮清空。47.76 秒切换到“在”。 |

从仓库根目录运行，依赖及预览字体设置见[项目说明](../../README.md#render-the-samples)。

```sh
cd packages/cantus_core
dart test test/dream_test.dart
cd ../cantus_flutter
flutter test --no-pub test/dream_test.dart
flutter test --no-pub tool/render_dream.dart
flutter test --no-pub --dart-define=STAFF=true tool/render_dream.dart
cd ../cantus_playback
dart test test/dream_test.dart
```
