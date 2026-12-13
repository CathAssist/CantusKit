# 福音前欢呼阿肋路亚

项目方提供的四声部样谱。引擎读取[校正后的 MusicXML](姜震-福音前欢呼·阿肋路亚（C）.musicxml)。[参考 MIDI](姜震-福音前欢呼·阿肋路亚（C）.mid) 和[简谱 PDF](姜震-福音前欢呼·阿肋路亚（C）.pdf) 保留原始内容，仅供验证。

保留原文件名中的“（C）”。三份文件的调号均为 F 大调，6/8 拍，按 3+3 分组。PDF 标记八分音符每分钟 80 拍，等于 MusicXML 和 MIDI 的四分音符每分钟 40 拍。全曲 8 小节，单遍 36 秒。

## 样谱校正

- 作曲者字段只保留姓名“姜震”。中文谱头根据 `type="composer"` 显示“作曲：姜震”。
- 歌词仅在 P1 第 1 行。第 7、8 小节的最后两个音分别用一对 `extend` 起止标记，第二个音沿用前一个字的源音符 ID。保留 32 个印刷歌词字和 34 个主旋律起音。

| 小节 | 歌词 | 音高 | 换音时刻 | 持续高亮区间 |
| --- | --- | --- | --- | --- |
| 7 | 路 | A4 → G4，保留原圆滑线 | 30.75 秒 | [29.25, 31.50) 秒 |
| 8 | 亚 | F4 → F4，第二次独立起音 | 33.75 秒 | [31.50, 36.00) 秒 |

末小节保留两个起音，不加 `tie`。简谱用弧线、五线谱用延唱线标出歌词的延续。参考 PDF 末小节只在第一个音下印“亚”，未画延唱弧线。

## 回归验证

[核心测试](../../packages/cantus_core/test/alleluia_test.dart)核对调拍、署名、延唱和各轨音高及起止时间。[展示测试](../../packages/cantus_flutter/test/alleluia_test.dart)逐小节核对参考简谱，在简谱和五线谱上检查歌词落点、点按定位、中文署名和实际高亮框。简谱预览用 `JianpuLyricMode.perVoice` 把歌词排在 P1 下方。

[播放测试](../../packages/cantus_playback/test/alleluia_test.dart)按 P1 至 P4 依次比对 34、30、19、19 个发声音符。原谱未指定力度，测试使用参考 MIDI 的钢琴音色和力度 71。48 kHz 下每个 MIDI tick 恰好对应 375 帧，同时验证变速时的歌词切换。

从仓库根目录运行，依赖和预览字体设置见[项目说明](../../README.md#render-the-samples)。

```sh
cd packages/cantus_core
dart test test/alleluia_test.dart
cd ../cantus_flutter
flutter test --no-pub test/alleluia_test.dart
flutter test --no-pub tool/render_alleluia.dart
flutter test --no-pub --dart-define=STAFF=true tool/render_alleluia.dart
cd ../cantus_playback
dart test test/alleluia_test.dart
```
