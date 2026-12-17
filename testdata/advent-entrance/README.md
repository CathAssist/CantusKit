# 将临期进堂咏

单声部和四声部测试共用一份 MusicXML，单声部取主旋律 `P1`。词曲署名已按参考 PDF 校正，孙静潜作词（`lyricist`），李振邦作曲（`composer`）。PDF 和 MIDI 是专业打谱软件的导出结果，供开发验证，运行时只需 MusicXML。

| 文件 | 验证用途 |
| --- | --- |
| [和声 MusicXML](将临期进堂咏和声.musicxml) | 引擎输入，MusicXML 3.1，10 小节，4/4 拍，四分音符每分钟 70 拍 |
| [单声部简谱 PDF](将临期进堂咏单声部.pdf) | 对照主旋律、节奏、连线和三段歌词的位置 |
| [四声部简谱 PDF](将临期进堂咏和声.pdf) | 对照四声部的纵向对齐、错拍进入、歌词和换行 |
| [四声部五线谱 PDF](将临期进堂咏五线谱.pdf) | 对照四个谱表及主旋律的音高、时值、加线、变音、符杠、连线和歌词 |
| [单声部 MIDI](将临期进堂咏单声部.mid) | 对照主旋律的 29 个发声音符 |
| [和声 MIDI](将临期进堂咏和声.mid) | 按 `P1` 至 `P4` 分轨对照 29、41、44、40 个发声音符 |

## 已知差异

- 同一音符的三段歌词在源谱里都标为第 1 行。导入时按出现顺序保留为第 1、2、3 行，包括重复的字。谱内没有整曲反复标记，选段顺序由 `PerformancePlan` 指定。
- 第 7 小节的 `P2` 有一个未配对的 `tie stop`。参考 MIDI 在此处重新起音。仅将相邻、音高相同且标记配对的延音合并。
- MIDI 在第 39 拍结束时释放最后一个音。谱面另有一拍休止，时间轴保留完整的 40 拍。

## 屏幕简谱

单声部取 `P1`。四声部默认分开排词，`P1` 在第 1 小节第 4 拍进入，`P4` 在第 2 小节第 1 拍进入。跟唱模式可把三段歌词放在整组音符下，只按所选声部的拍点显示。两种模式都保留原始歌词。屏幕宽度和字号决定换行位置。

展示包的[简谱回归测试](../../packages/cantus_flutter/test/advent_entrance_test.dart)逐小节比对参考 PDF 的数字、休止、八度、变音、附点、减时线、延音横线和三段歌词。连线形状、换行和多声部对齐另做视觉检查。第 6 至 7 小节 `P2` 的外层连线缺少对应的 XML 起点，保留标记配对的内层连线。

## 屏幕五线谱

参考 PDF 三页依次为第 1–4、5–7、8–10 小节。四声部均按源谱的第二线 G 谱号、一个降号和 4/4 拍排版，单声部对照首行 `P1`。保留男低音第 4 小节 F3 的三条下加线。源谱没有符杠标记，按拍组补齐，连续八分音符在 4/4 拍中以半小节为界。男高音第 7 小节的还原 B 后，第 8 小节提示恢复降 B。第 6 至 7 小节女低音只绘制 XML 中能配对的延音线。

[逐小节测试](../../packages/cantus_flutter/test/advent_entrance_test.dart)使用从五线谱 PDF 核对的音位、时值、附点、临时变音和连杠状态，检查四个宽度下的单声部与四声部及三段歌词。[排版及交互测试](../../packages/cantus_flutter/test/staff_test.dart)检查全谱 180 个音符及休止符、324 处歌词的定位、跨行连线、切换谱式和高亮。PDF 仅供对照，屏幕预览依据可用宽度重排，并在谱头显示速度及左对齐的两行署名。

## 本地伴奏

播放器只读上述 MusicXML。试听演奏一遍，单声部独奏 `P1`，四声部同时演奏 `P1` 至 `P4`。源谱未指定音色和力度，两份 MIDI 使用钢琴（程序号 0，对应 MusicXML 编号 1）和力度 71，试听采用相同设置。四声部总增益设为 0.5，为齐奏留出约 6 dB 余量。两版均保留开头三拍休止和结尾一拍休止，时长约 34.29 秒。

[播放回归测试](../../packages/cantus_playback/test/advent_entrance_test.dart)将 48 kHz 采样帧换回 MIDI 每拍 192 tick 的坐标，核对每个音的音高、起音、松键、力度和音色编号。MIDI 的松键是包络开始衰减的位置，声学余响可进入休止。输出为 `packages/cantus_playback/build/previews/advent-melody.wav` 和 `advent-choir.wav`。

## 验证命令

在仓库根目录运行以下命令，依次检查 MIDI、简谱、五线谱和伴奏。默认导出简谱，`STAFF=true` 导出五线谱。两种预览默认输出单声部和共享歌词的四声部版本，追加 `PER_VOICE=true` 输出分声部歌词版本。

```sh
cd packages/cantus_core
dart test test/advent_entrance_test.dart
cd ../cantus_flutter
flutter test test/advent_entrance_test.dart test/staff_test.dart
flutter test tool/render_advent.dart
flutter test --dart-define=PER_VOICE=true tool/render_advent.dart
flutter test --dart-define=STAFF=true tool/render_advent.dart
flutter test --no-pub --dart-define=STAFF=true --dart-define=PER_VOICE=true tool/render_advent.dart
cd ../cantus_playback
dart pub get
dart test test/advent_entrance_test.dart
dart run tool/render_advent.dart
```
