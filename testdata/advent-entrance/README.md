# 将临期进堂咏

本目录保存项目方提供的原始测试素材。两份 MusicXML 逐字节相同，均为四声部谱，因此仅保留和声版。单声部测试从同一份谱选取主旋律 `P1`。PDF 和 MIDI 是专业打谱软件的导出结果，供开发验证，运行时只需 MusicXML。

| 文件 | 验证用途 |
| --- | --- |
| [和声 MusicXML](将临期进堂咏和声.musicxml) | 引擎输入，MusicXML 3.1，10 小节，4/4 拍，四分音符每分钟 70 拍 |
| [单声部 PDF](将临期进堂咏单声部.pdf) | 对照主旋律、节奏、连线和三段歌词的位置 |
| [和声 PDF](将临期进堂咏和声.pdf) | 对照四声部的纵向对齐、错拍进入、歌词和换行 |
| [单声部 MIDI](将临期进堂咏单声部.mid) | 对照主旋律的 29 个发声音符 |
| [和声 MIDI](将临期进堂咏和声.mid) | 按 `P1` 至 `P4` 分轨对照 29、41、44、40 个发声音符 |

## 已知差异

- 同一音符的三段歌词在源谱里都标为第 1 行。导入时按出现顺序保留为第 1、2、3 行，包括重复的字。谱内没有整曲反复标记，选段顺序由 `PerformancePlan` 指定。
- 第 7 小节的 `P2` 有一个未配对的 `tie stop`。参考 MIDI 在此处重新起音。仅将相邻、音高相同且标记配对的延音合并。
- MIDI 在第 39 拍结束时释放最后一个音。谱面另有一拍休止，时间轴保留完整的 40 拍。
- 参考 PDF 标注了词、曲作者，MusicXML 仅有词作者的署名文本。预览按 XML 显示。

## 屏幕简谱

单声部取 `P1`。四声部默认分开排词，`P1` 在第 1 小节第 4 拍进入，`P4` 在第 2 小节第 1 拍进入。跟唱模式可把三段歌词放在整组音符下，只按所选声部的拍点显示。两种模式都保留原始歌词。屏幕宽度和字号决定换行位置。

展示包的[简谱回归测试](../../packages/cantus_flutter/test/advent_entrance_test.dart)逐小节比对参考 PDF 的数字、休止、八度、变音、附点、减时线、延音横线和三段歌词。连线形状、换行和多声部对齐另做视觉检查。第 6 至 7 小节 `P2` 的外层连线缺少对应的 XML 起点，保留标记配对的内层连线。

在仓库根目录运行以下命令，依次检查两份 MIDI、简谱和真实绘制结果。预览脚本默认输出单声部和共享歌词版，添加 `PER_VOICE=true` 输出分声部歌词版。

```sh
cd packages/cantus_core
dart test test/advent_entrance_test.dart
cd ../cantus_flutter
flutter test test/advent_entrance_test.dart
flutter test tool/render_advent.dart
flutter test --dart-define=PER_VOICE=true tool/render_advent.dart
```
