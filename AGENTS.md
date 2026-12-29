# CantusKit 协作指南

## 项目边界

CantusKit（咏谱）是面向 Flutter 的通用乐谱引擎，服务于万有真原将独立开发的教会礼仪年歌本。歌本与现有播放器相互独立。礼仪年历、节期与选曲、教区内容、用户收藏、账户、页面交互、下载和服务端接口留在应用层。引擎不依赖这些业务，也不要把圣歌、中文、SATB 四部或特定调号写死在通用模型里。

服务端只提供 MusicXML 源谱。客户端负责解析、排版、播放与同步，源谱和所需资源缓存后应能离线使用。避免要求服务端额外生成 MIDI、音频、LRC 或图片。管风琴或钢琴伴奏来自谱内编写的独立声部。音色资源随客户端提供或本地加载。

## 架构与依赖

先检查实际文件和测试。各包都在 `packages/` 下，对外入口为各自的 `lib/<包名>.dart`。展示包与播放包分别依赖纯 Dart 核心包，由上层应用组合。核心不依赖 Flutter、状态管理框架或平台插件。

| 包 | 职责 |
| --- | --- |
| `cantus_core` | 用 `xml` 读取和校验 MusicXML、规范化 ID，管理书面乐谱、声部选择、演唱路线和时间查询 |
| `cantus_flutter` | 乐谱排版、绘制、点按、缩放、滚动与动态高亮，支持首调数字简谱和五线谱 |
| `cantus_playback` | 音符调度、分声部混音、本地音色、PCM 合成、WAV 导出、设备播放与时钟 |
| `cantus_pdf` | 可选的 Flutter 乐谱矢量导出，依赖核心和展示包，文件保存与分享留给宿主 |

`cantus_flutter` 按谱式组织内部实现。`lib/src/shared/` 维护谱头、文字测量与绘制、分栏、换行、歌词行、跨行连线配对、手势、点按定位和播放高亮。`lib/src/jianpu/` 和 `lib/src/staff/` 分别处理简谱和五线谱特有的记谱、间距与绘制。应用、测试和预览工具统一导入 `package:cantus_flutter/cantus_flutter.dart`。

重构时保持公开接口兼容。确有独立依赖和复用需求时再拆包，避免预建空模块。

解析一次得到书面乐谱 `Score`。简谱与五线谱分别排版，通过源音符 ID 关联演奏事件。`PerformancePlan` 指定实际演唱顺序，`Timeline` 为歌词、高亮和音频调度提供同一时间基准。改变字号、横竖屏、谱式或可见声部只更新排版。静音、独奏和音量只改变混音。跟唱声部独立选择，切换上述状态保持播放位置。

## 分阶段开发计划

前四阶段已实现纯 Dart 核心、Flutter 数字简谱、本地伴奏引擎和 Flutter 五线谱。第五阶段的长谱、内存、离线资源、跨包验收及分平台构建检查见 [交付指南](tool/acceptance/README.md)。平台构建以各自的实际产物和检查结果为准，移动设备外放和蓝牙的端到端延迟仍需实测。当前不提供 MIDI 导出。

1. **纯 Dart 核心**。补齐乐谱、乐器、谱表、节拍和记谱信息。完善 MusicXML 解析、诊断、变速和反复。支持按声部独立控制显示、混音和跟唱，按小节区间编排选段、固定副歌及前后奏。用样谱和边界测试验证时间与歌词。
2. **数字简谱**。用 Flutter 实现多声部对齐、自动换行、缩放和点击定位。验证窄屏、长歌词、和弦、调号与复拍子。
3. **本地伴奏及同步**。在 `cantus_playback` 中从统一时间轴调度音符，接入本地音色库和音频时钟，支持播放、暂停、定位、倍速、移调及混音。检查跨小节延音、歌词高亮、静音和真机延迟。
4. **五线谱**。`StaffView` 在 Flutter 中离线绘制，和简谱共用排版与交互逻辑。沿用原 `CantusController`、`Timeline` 和位置通知，切换时定位当前谱行。对照专业软件导出的五线谱验证音高、节奏、连线及多声部歌词。
5. **性能与交付**。验证长谱、内存、离线资源和各平台打包。用多段歌词、四部人声加管风琴的曲目验收播放中切换谱式及声部、单独听伴奏、歌词同步。

## MusicXML 和模型

1. 首选 UTF-8 MusicXML 4.0 `score-partwise`。字符串入口读取未压缩 XML。`readMusicXmlBytes` 和 `readMusicXmlDocumentBytes` 按内容识别 UTF-8 XML 或 MXL，网络下载与缓存由宿主负责。MXL 最多 256 项、解压总计最多 32 MiB，仅读取 `META-INF/container.xml`（最多 256 KiB）及首个 rootfile 指向的主谱，支持未加密的存储和 Deflate 条目。新增支持时说明输入边界，并为会破坏时序的未支持结构提供诊断。
2. 声部按 part、staff、voice 组合识别。允许每部独立 part，也允许同谱表多 voice。按源文档顺序处理音符、休止、backup、forward。和弦附加音复用前一主音起点。按小节顺序协调各 part，弱起使用实际时长。保留音名、alter 和八度以区分等音拼写。
3. 使用整数刻度或有理数记录谱面位置。duration / divisions 表示四分音符单位的长度。显示时还需考虑 type、dot、beam、time-modification。避免逐音符取整积累时间误差。区分书写音高、实际发声音高与首调简谱级数。
4. 外部 XML 库可能忽略 lyric 的 extend 或 time-only。替换解析库前用现有样谱回归，保留歌词行号、延唱、适用轮次及文本。

### 第一阶段接口与输入边界

- `readMusicXml` 返回 `Score`，`readMusicXmlDocument` 额外返回补齐音符 ID、修正重复歌词行号的 XML 供排版器使用。保留源谱原有音符 ID。缺失 ID 时按文档中的 part、小节和音符顺序生成并避开冲突。跨版本保存位置应使用源谱提供的稳定 ID。
- `Measure.harmonies` 保存可打印的和弦标记，包含 part、可选 staff、小节内 tick 和文字。按当前游标加上 `offset` 乘当前 divisions 对应的刻度换算，允许小节内正负偏移。标记不推进游标，不生成发声音符。支持根音、常用和弦类型、自定义后缀和斜线低音。无法表达的功能和声、复合根音或显式级数修改记录 `harmony` 诊断。
- `Score.parts` 保存名称和乐器，MIDI 通道、音色等保留 MusicXML 原有编号。`Score.voices` 与 `Score.lyricLines` 枚举声部和歌词行。`Score.notation` 按音符 ID 查找记谱信息。`Measure.staffFor` 查询继承后的谱表属性，`Measure.soundingMidi` 从书写音高及移调计算实际音高。
- `NoteNotation.marks` 保存音符和休止符上的普通、尖角、方形、双尖角和双方形延长记号，以及颤音、回音、逆回音、波音和逆波音。简谱、五线谱和 PDF 按上下位置绘制，同一和弦的相同记号只画一次，不改变播放时值。单音震音支持一至三划显示，五线谱普通无符尾符干上直接画斜线，其余情况与简谱共用上下记号区域。双音、自由震音和复杂装饰音保留诊断。扩展字形时同步更新 `packages/cantus_pdf/tool/pdf_fonts.py`，用 `--music-only` 重建打印字体。简谱导出根据 `JianpuSystem.hasNoteMarks` 加载音乐字体。
- 倚音使用 `NoteNotation.grace`，保留独立 ID 和书面起点，`ScoreNote.length` 为 0，不推进游标。两种谱式在同一刻度的主音前排小音符，优先与主音同行。播放按同声部同小节相邻音符的实际时长借时，优先遵循 `steal-time-previous` 和 `steal-time-following`。缺省从后音借，末尾无后音时从前音借，每个起音最多 60 毫秒，整组最多占借时音符的四分之一。倚音和弦同时起音。无词的前倚音沿用主音歌词及其来源。点按歌词从该轮首次高亮该字的前倚音开始，点按音符仍定位自身起音。无法安全借时或指定 `make-time` 时明确报错。超出支持范围的倚音时值按八分音符显示并记录 `grace-type`。
- 按小节起始的调号、拍号、谱号和移调更新谱表。`Measure.staffFor` 保持小节起始语义，`Measure.clefChanges` 按 tick 保存后续谱号，`staffAt(voice, tick)` 查询指定位置。按谱面时间继承到下一小节。支持整数 divisions 及顺序变化、单一分母的组合拍子、简单节拍器标记、含小节内偏移的 sound 速度。偏移不跨小节。发声时间按速度分段积分，保留跨变速点的长音。
- 支持整曲、非嵌套分段反复和成对的一房、二房。所有标注分房起点的声部均隐藏时，`Measure.hideEnding` 只隐藏括线和编号，不改变访问路线。谱内每段最多 16 轮，时间轴最多 10 万次小节访问、100 万个事件。提示音符、嵌套反复、复杂结尾、多重回跳、跳转混用分房、跳转目标或反复策略不明以及暂不支持的小节内谱表变更须明确报错。可忽略的已知标记记录到 `Score.diagnostics`，带 part 和小节索引。完整边界见 README。
- `Measure.words` 保存普通 direction 文字，同组 words 拼读，越界文字记录 words-offset 诊断，按可见 part、staff、voice 和印刷 offset 对齐，放在歌词与音符之外。文字不产生奏法。简谱、五线谱及 PDF 的 tenuto 保持音横线默认在音符上方，`placement="below"` 时在下方。保持音与空白或逗号型 breath-mark 只显示。staccato 只把松键所在音段发声缩短为一半，不截断向后延音。accent 起音力度乘 1.25，上限 127。书面事件与歌词时钟不变。
- 简谱、五线谱和 PDF 共用一、二房分段括线，start 处编号，stop 收口，discontinue 不收口。按谱行裁切，跨行或多声部不重复编号。
- `Score.jumpRoute` 支持一次具名 D.S. al Fine 或 D.S./D.C. al Coda，以及配合无分房反复线的单次回跳。sound 的 segno、coda 在小节头，dalsegno、dacapo、tocoda、fine 在小节末，目标名称必须配对。跳回指令在末小节或紧邻尾声前。反复段不能穿越跳转边界或包含回跳小节，返回区内须明确 after-jump，与 Fine 或 To Coda 同处一个小节末时只接受 no。按实际访问次数取词，显式路线优先。用 `testdata/support/navigation.musicxml` 验证。
- 无反复线时，单个末尾 D.C. 配合前面的 Fine。解析小节末的 `sound dacapo="yes"`、`fine="yes"` 及独立的 D.C.、Fine 文字，合并跨声部标记。`Score.daCapoFine` 是 Fine 所在小节的零基索引。简谱与五线谱都在原小节末显示跳转记号，拆行时只标一次。
- `<time><senza-misura/></time>` 清除旧拍号，`StaffAttributes.freeTime` 继承到下一处拍号。两种谱式在进入自由节奏时标出 Senza misura，不推断拍组，保留显式符杠。五线谱支持倍全音符与倍全休止符。

## Flutter 乐谱视图

- 简谱和五线谱视图可通过 `layoutErrorBuilder` 显示排版阶段的 `UnsupportedError`，排版条件改变后重试。未设置时照常抛出。演示在五线谱视图中显示错误，避免在挂载前重复排版。直接调用 `buildSystems` 和 PDF 导出仍抛出排版异常。
- `JianpuView` 与 `StaffView` 共用 `ScoreHeader`。中文署名整块靠右，块内左对齐，作词在上、作曲在下，角色前置并用全角冒号分隔。繁体中文使用“作詞”。从 MusicXML 读取姓名，其他语言保留源署名。
- 两种视图共用 `ScoreViewport`。用 `ScoreHit.positionIn` 通过 `Timeline.eventsInMeasure` 在目标书面小节的历次访问中按源音符、歌词行和演唱轮次定位，切换谱式后首次挂载时定位播放小节。改变宽度、字号或可见声部时保留阅读位置。`JianpuSystemPainter`、`StaffSystemPainter` 绘制静态谱面，整组懒加载。滚动范围使用实测总高度，避免低估长谱末行的位置。音符和歌词高亮只在活动事件变化时更新，勿每帧重新解析或排整首谱。
- 两种谱式的播放底色和竖线由样式的 `playhead` 指定，独立绘制在谱面下方。用 `Timeline.writtenPositionAt` 取得书面小节索引和小节内连续刻度，按排版列插值，兼顾变速、长音、空档和拆行。两种视图默认 `followPlayback: true`，换小节或换行时按需滚动。关闭后仍显示高亮，重新开启时定位当前行。演示在「声部 → 歌词与谱面」提供开关。
- 视图按来源乐谱、谱式、宽度、字号、样式及可见声部复用最近两份排版。缓存静态矢量图时独立绘制高亮。重复乐段只能复用几何信息，保留实际小节号、源音符、歌词行和演唱位置。遇到延唱、连线或反复记号时走完整排版。改动后运行 `tool/acceptance/benchmark/rehearsal.dart` 分开核对首次显示、切换、重排和高亮。
- 同一组谱行共享每小节的横坐标。只需要刻度时用 `Score.columnTicks`，按可见声部汇总起音、休止、拍点、可选和弦和小节两端，去重后升序返回。简谱另补延音横线。需要按宽度换算坐标时用 `Score.columns`。即使某一拍没有新音，也要能定位延音。共同决定换行，避免每个声部独立换行。
- 排版层以实际字形和歌词宽度求最小间距，为升降号、上下八度点、减时线、附点、连线和歌词预留空间。保留音符与歌词命中矩形，便于点按定位。支持会众单旋律和诗班多声部显示，允许各声部有不同歌词。
- 两种谱式都按屏幕可用宽度和字号排版。先用 `TextPainter` 测量，通过 `JianpuLayout` 或 `StaffLayout` 决定整组换行。优先保留完整小节。单小节过宽先按各声部共同的拍组边界拆行，仍放不下才按共享列拆行，跨行连线须续画。不要按 A4 纸面尺寸缩放或固定每行小节数。
- 简谱和五线谱共用 `shared/harmony.dart`，在换行前为和弦预留宽度，长音中途换和弦也要按 tick 定位。只取可见 part 和谱表的标记，同一拍点相同文字合并，不同文字分行。窄屏放大时，超宽和弦只缩小自身，缺失的升降号用 Bravura 补齐。`ScoreSystem.harmonies` 提供实绘矩形，两种样式均可用 `showHarmonies: false` 关闭。
- `JianpuStyle.octaveShift` 只改变有音高数字的八度点，默认 0，范围 −9 至 9。具体曲目由调用方选择，禁止改写源音高或联动音频移调及五线谱。
- 简谱的单个音符按书写时值最多展开 4096 个四分音符单位。超过上限或延音标记间距小于一个刻度时抛出 `UnsupportedError`，避免异常连音比例导致过度展开或重叠。
- 简谱、五线谱和 PDF 共用 `JianpuLyricMode`。两种视图和排版器都接收 `lyricMode` 与 `lyricVoice`。默认的 `automatic` 比较可见人声的歌词行、文字、起音、延唱和适用轮次。完全一致才共用一套，否则各自对齐。显式传入可见的 `lyricVoice` 时按它跟唱。`shared` 固定共用一套，未指定时选第一个有词的可见声部。`perVoice` 固定各声部单独排词。共享歌词放在整组谱表下方，按来源声部的起音对齐，保留全部段落及源音符 ID。五线谱的歌词延唱线跟随歌词，延音线和圆滑线留在原谱表。
- `StaffLayout` 为每个可见声部分配一行谱表。同声部和弦共用符干。按书写音名、八度、谱号和调号排音，播放移调不改变谱面。支持 G、F、C 谱号和最多七个升降号，小节起始的谱号、拍号或调号改变时整组另起一行。小节内换谱号在相应位置绘制小谱号，续行使用当时有效的谱号。未指定谱号时用第二线 G 谱号。临时变音按声部、八度和小节管理，提示前一小节的变音恢复。优先尊重源谱的符干与符杠，缺失时按拍组推断。延音线、圆滑线和歌词延唱线分别处理。
- 目前五线谱不将多个声部合并到同一谱表，尚未覆盖完整的表情记号。微分音、超出支持范围的谱号和时值、单列已超过可用宽度时抛出 `UnsupportedError`。使用随包提供的 [Bravura](https://github.com/steinbergmedia/bravura) 原字体，分发须保留 [OFL 许可](packages/cantus_flutter/assets/bravura/OFL.txt)。[Verovio](https://github.com/rism-digital/verovio) 仅用于桌面方案验证，未引入运行时依赖。
- `JianpuSystemPainter.draw` 和 `StaffSystemPainter.draw` 接受 `ScoreCanvas`，屏幕与打印共用静态绘制。新增绘制操作时同步更新 Flutter 和 `cantus_pdf` 的绘制实现。`ScorePath` 保留贝塞尔控制点，文字绘制同步使用传入的 `TextPainter`。打印使用 `ScoreHeader.credits` 取得本地化署名。移动端歌词默认用系统字体，Android 8+ 和 iOS 通过 `cantus_pdf/outlines` 读取系统字形轮廓。中文字体子集只留在桌面和 Web 演示，禁止随移动端引擎打包。五份内置样谱的两种谱式用 `demo/test/bundled_pdf_test.dart` 验证无位图。

## 演唱顺序与歌词

- `PerformanceSection(start, end, verse: ...)` 使用从零开始、左闭右开的小节索引。`PerformancePlan.verses` 按所选歌词行顺序逐次走完书面小节。显式路线按同一书面小节的实际访问次数计算轮次。章节指定的行号优先于全局固定行。
- `Timeline.visitAt` 覆盖没有音符的空档，`visitIndexAt` 返回该次演唱在 `visits` 中的零基索引。位置小于零或大于等于总时长时，两者都返回 `null`。按演唱顺序切换小节时使用此索引。`activeAt` 包含休止符。高亮歌词要同时使用 `lyricSourceId` 和 `lyricLineOf`。`CantusController.at` 提供可见事件、混音选中的有音高事件、跟唱歌词三组结果。允许多个声部独奏，静音优先，音量范围为 0 至 1。切换这些状态不重建时间轴。
- 一个源音符可有多个 Occurrence，每次演唱有独立轮次、时间区间和歌词。默认遵循谱内反复，上层显式传入的演唱路线替代自动反复。限制路线展开规模，拒绝无法正确展开的结构。
- lyric number 是行标识。默认以轮次选择行，单行复用，也可指定固定行。time-only 限定实际轮次。选唱第 1、3、5 段和每次都唱相同副歌时，歌词行与实际轮次分别计算。自由吟唱保留原谱时值和速度，长音下的整句歌词同时高亮。
- D.C. al Fine 默认完整演唱后回头一次，到 Fine 结束。若开头到 Fine 没有多行歌词，其后全为自由节奏且多行歌词的行号集合一致，按 `Score.daCapoVerses` 的排版顺序唱各段，开头和每段后唱一次答句。最多 16 段。固定行只选一段并保留前后答句，显式 `PerformancePlan` 仍覆盖谱内路线。三包及演示共用原创样谱 `testdata/support/free_time.musicxml` 验证。
- 固定选段时按声部判断共用尾句。用最后一个多行歌词音符确定可复用尾句的段落，按 `Score.lyricLines` 的实际排版顺序识别首行。其他行的歌词和延唱结束后，才复用剩余的首行歌词。保留实际歌词行、源音符 ID 和 `time-only` 约束，主歌中间缺字不套用此规则。严格按指定行选词时给 `Timeline` 或 `CantusController` 传 `reuseSharedEndings: false`。
- 同一音符的歌词行号重复时，保留首行编号，按出现顺序给重复行分配该音符未使用的正整数，并记录 `duplicate-lyric-number`。不要根据歌词文本去重。
- `Timeline.events` 保留每个书面音符。`Timeline.soundingNotes` 仅合并同声部、同发声音高、时间相接且当前轮次 `tie` 配对的音符。未配对的结束标记仍需起音。没有新歌词的延音续音沿用原歌词。
- 一字多音用 extend，音符变化时保留歌词源 ID。发声延音 tie、乐句 slur 与歌词延唱分别建模。不要按字符串下标逐音分字。跟唱声部应可选择，只听伴奏时仍能查询人声歌词。
- 以实际播放位置查询左闭右开时间区间。Flutter Ticker 仅触发刷新，勿用帧数累加时间。暂停、拖动、倍速和后台恢复后重新查询。在真机上分别评估外放和蓝牙延迟。

## 本地伴奏与同步

- `CantusRenderer` 以同一 `CantusController.timeline.soundingNotes` 编排起音和松键，按绝对位置换算采样帧。反查谱面时间时保留小节及书面音符的起止位置，避免帧取整导致换字时仍高亮前一个字。声部按 part、staff、voice 区分。转调使用实际发声音高加半音偏移，变速只改变时值。调整倍速或移调须保留当前谱面位置。
- `Timeline.beats` 按实际小节访问和分段速度惰性生成拍点。每小节取首个有拍号的谱表，按 `TimeSignature.groups` 分组，缺拍号时按四分音符。任一谱表显式自由节奏时，`Measure.freeTime` 为真，整小节不生成拍点，节拍器静音，回到有拍号的乐段自动恢复。标为 `implicit="yes"` 或编号为 0 的不足拍首小节按弱起靠后对齐。每小节最多 4096 拍，全程最多 100 万拍。手动构造的乐谱要能用整数刻度表示拍号分母对应的时值，避免拍点和排版列因取整漂移。
- 随谱节拍器由 `CantusRenderer.metronomeGain` 或 `CantusPlayer.configure(metronomeGain: ...)` 控制，范围 0 至 1，默认 0 关闭。按绝对帧混入干声，首拍加重，受总音量控制，独立于声部、移调和混响。只改节拍音量或总音量（`masterGain`）时，下一块 PCM 生效，不重启设备。`CantusPlayer.configure(ambience: ...)` 切换混响时保留谱面位置。演示只在预览混音中打开节拍器，导出 WAV 时独立创建无节拍声的渲染器。
- `InstrumentBank` 使用 MusicXML 的一基编号，由播放库的 `BuiltInTone.values` 提供钢琴 1、合唱 53（立体声采样）两种音色。验收应用在宿主层提供管风琴伴奏。未注册的编号默认回退到钢琴。演示层只负责本地化名称和切换。用 `CantusRenderer.withSettings(programs: ...)` 或 `CantusPlayer.configure(programs: ...)` 替换声部音色映射，省略时保持原选择，传空映射恢复原谱。可注入 `PlaybackInstrument` 或加载本地归一化单声道 PCM 构造 `SampleInstrument`。音色要能从任意采样位置继续演奏，避免拖动到延音中间重新起音。按谱中写出的声部合成，不自动编配和声。
- `CantusPlayer` 和 `renderWave` 通过相同的 `PcmReader` 读取交错双声道 PCM。设备回调只搬运采样，缓冲不足时补静音并计数，补入的帧不推进谱面。定时器只补充缓冲和发布位置。用 `player.positions` 更新两种谱式共用的 `ValueNotifier<Duration>`。释放页面时取消订阅并调用 `player.dispose()`。
- 钢琴按频率、力度和绝对位置缓存纯音色采样，单个渲染器上限 16 MiB。合唱按需解码并共享 15 组立体声采样，按音区使用原始调音和循环点。用 `packages/cantus_playback/tool/extract_choir.py` 生成采样数据，分发时保留 [音源许可](packages/cantus_playback/NOTICES)。混音、包络和混响在读取时计算，自定义音色按调用方要求的范围渲染。保持纯 Dart 合成和宿主音频输出解耦。
- 原生输出使用 Dart 构建钩子，macOS 和 iOS 接 Audio Unit，Android 8.0 及以上接 AAudio，Windows 和 Linux 使用播放包内置的 miniaudio 队列。miniaudio 头文件随包提供，更新时同步核对 `NOTICES` 中的版本、校验值和许可。其他输出可实现 `AudioOutput`。宿主负责音频会话、焦点、中断和生命周期。设备取帧、音频实际传到扬声器或耳机是不同的时间点，记录测试平台和测量方法。

## AI 识谱批次验收

仅在执行已有的 AI 识谱转 MXL 批次任务时适用。每批使用最新 main，在原有逐谱校对、渲染及播放检查之外，按 [上传前验收](tool/mxl_audit/README.md#上传前验收) 对本批最终候选 MXL 运行 `dart run bin/audit.dart --preflight`，在首次上传之前完成整批检查。每次修订后更新清单并复查。逐首核对本轮 complete.json 中的 ID、状态及实际文件 SHA-256。禁止上传 BLOCK、未完成复核或验收结果缺失的文件。REVIEW 需对照原谱逐项核实并记录结论，无法确认的留待人工复核。保留原有任务的选曲、顺序、上传授权范围和回读核验要求，验收工具本身不授权上传。批次报告附验收结果，勿将批次数据或凭据提交到仓库。

## 开发与验证

[桌面与 Web 演示](demo/README.md)在 `demo/` 中组合四个包，从本地或 HTTP(S) 直链读取 MusicXML / MXL。预览统一用 `CantusPlayer` 流式合成 44.1 kHz 双声道，按已消费帧数更新谱面。桌面端共用播放包的内置设备输出，Web 通过 `AudioOutput` 对接 Web Audio API。仅导出 WAV 时组装完整音频并检查 128 MiB 上限。Web 音频同步测试用 `CHROME_EXECUTABLE="$PWD/tool/test_chrome.sh" flutter test --no-pub --platform chrome test/web_playback.dart`。播放包的 `lib/cantus_synthesis.dart` 单独导出不依赖 FFI 的音色、PCM 合成和 WAV 导出接口。原生入口继续导出相同接口。文件访问和 Web 音频适配留在示例层。修改演示时在 `demo/` 下运行 `flutter pub get`、`flutter analyze --no-pub`、`flutter test --no-pub` 和 `flutter build web --no-pub --no-web-resources-cdn`。桌面构建分别在对应主机运行 `flutter build windows`、`flutter build macos` 或 `flutter build linux`。

Web 演示支持 `?mxl=<编码后的乐谱直链>`，启动时只读取一次，复用手动链接导入。未传参数时打开默认示例。GitHub Pages 在 `/CantusKit/` 子路径下运行。

从仓库根目录运行 `tool/verify.sh` 检查四个包、独立的 Flutter 验收应用、桌面与 Web 演示和长谱基准。缓存齐备后可加 `PUB_OFFLINE=1`。用 `tool/package.sh android`、`ios` 或 `macos` 检查对应平台的发布构建、离线资源和音频原生库。`linux-aot` 仅验证 Linux x64 的 AOT 和资源。生成的工程和产物留在 `build/` 下。切勿把可控输出队列的测试、编译成功或资源检查当作真机试听。

单独验证纯 Dart 核心不需要 Flutter SDK。

```sh
cd packages/cantus_core
dart pub get
dart format --output=none --set-exit-if-changed lib test example
dart analyze --fatal-infos
dart test
dart run example/main.dart
```

修改相应行为时补充回归测试。`example/choir.musicxml` 覆盖错拍、同谱表多声部、延唱、换段和变速。320 ms 与 5320 ms 应指向同一音符 S0_1，歌词分别为“晨”和“晚”。`example/morning.musicxml` 覆盖四个独立人声和管风琴和弦。使用原创或授权明确的测试素材。不要将模拟时间查询描述为真机播放测试。公开 API 和输入支持范围变化时更新 README 与此文件。

从仓库根目录验证 Flutter 简谱和五线谱。预览命令默认使用 macOS 本机字体，其他平台可用 `--dart-define=DIGITS=...` 和 `--dart-define=CJK=...` 指定字体文件。

```sh
cd packages/cantus_flutter
flutter pub get
dart format --output=none --set-exit-if-changed lib test tool
flutter analyze --no-pub
flutter test --no-pub
flutter test --no-pub tool/render_advent.dart
flutter test --no-pub --dart-define=PER_VOICE=true tool/render_advent.dart
flutter test --no-pub --dart-define=STAFF=true tool/render_advent.dart
flutter test --no-pub --dart-define=STAFF=true --dart-define=PER_VOICE=true tool/render_advent.dart
flutter test --no-pub tool/render_father.dart
flutter test --no-pub --dart-define=STAFF=true tool/render_father.dart
```

从仓库根目录验证本地伴奏。播放包的测试不需要音频设备。`--check` 另行打开实际设备，以零主音量验证预加载、时钟、定位和暂停。去掉该参数可播放四声部，用 `--solo` 播放主旋律。

```sh
cd packages/cantus_playback
dart pub get
dart format --output=none --set-exit-if-changed hook lib test tool
dart analyze --fatal-infos
dart test
dart run tool/render_advent.dart
dart run tool/play_advent.dart --check
```

[将临期进堂咏](testdata/advent-entrance/) 是项目方提供的真实回归样谱。单声部和四声部共用同一份 MusicXML。核心包与播放包共用 `testdata/support/reference_midi.dart` 核对两份 MIDI。播放测试将音频帧反算到参考 MIDI 的 tick，核对起音、松键、音高、力度和音色编号。展示包的简谱和五线谱回归测试使用从三份参考 PDF 人工核对的逐小节记谱及歌词。修改排版后查看 `packages/cantus_flutter/build/previews/` 内的真实 Flutter 渲染，检查窄屏、宽屏、跨行连线和错拍歌词。参考 PDF 的分页与换行不作为屏幕排版约束。保留原始文件，MIDI、PDF 只用于验证。

[倚音和换谱号](testdata/grace/) 的四份 CC0 原谱供三个包的 `test/grace_test.dart` 共用。保留原 XML，不使用删减过的兼容版。检查《圣母颂》的三段歌词、《摇篮曲》的反复、《小夜曲》的同步倚音与《致爱丽丝》的左手谱号。

[父亲啊父亲](testdata/father/) 覆盖半拍弱起、26 个和弦标记、简谱显示八度和从小节中途开始的共用尾句。三个包都用 `test/father_test.dart` 回归。预览用 `octaveShift: 1` 对照简谱 PDF。单遍 MIDI 有 62 个音，两遍演唱由显式路线指定。第 60 秒处两个相邻的“你”对应不同源音符和不同歌词行。

## 原图简谱记法

- 原谱带数字八度点时，可在每个有音高的音符用 `notations/other-notation`，`type="single"`、`print-object="no"`，文字为 `cantuskit:jianpu-octave=N`。N 是 −9 至 9 的整数（正为上点，负为下点，0 为明确无点），按原图逐音读取；不是音高移调量。简谱及其 PDF 默认使用该值，没有该项才按书写音高和调号推导。显式的宿主 `JianpuStyle.octaveShift` 仍是额外显示偏移。未知或非法扩展不会改变播放；非法值和同音符重复值记录 `jianpu-octave` 诊断并回退。五线谱、音高、歌词对位与演奏计划不读这个扩展。
- `identification/miscellaneous/miscellaneous-field` 可选：`name="cantuskit:jianpu-lyrics-after-part"` 填原谱共有歌词所在上方的 part ID（仅已共享的歌词块，目标不可见则置于可见声部下方）；`name="cantuskit:jianpu-shared-lyrics-part"` 指明原谱共用词的对位声部 ID（仅明确共用词时写入；宿主可指定歌词声部或分声部显示，不改变各声部原有歌词）；`name="cantuskit:jianpu-source-unmarked-tempo"` 填 `yes` 仅隐藏无明确起始速度时的简谱谱头默认速度，不改变播放速度、显式速度或五线谱。其他阅读器无需识别这些扩展，放行前需用当前 CantusKit 默认渲染核对逐声部、逐小节的谱面。
