# 简谱转 MXL 批量验收

用于把 AI 识谱结果分给校对人员。只读本地乐谱，调用同一仓库的 cantus_core。无需 Flutter，不联网取谱，不修改乐谱，不自动去重、签收或发布。请另行保管原图和人工结论。

## 快速使用

将工具目录放在 CantusKit 根目录下的 `tool/mxl_audit`，使用 Dart 3.11 至 3.x。首次获取依赖需要访问 pub.dev。在仓库根目录执行以下命令。

```sh
cd tool/mxl_audit
dart pub get
dart analyze --fatal-infos
dart test
dart run bin/audit.dart --out build/repo ../../testdata
dart run bin/audit.dart --manifest example/father.json --out build/father ../../testdata/father
```

后两条样例有待复核项目，各自预期返回 1。实际批次先把外层 ZIP 解压到独立目录，保留每首的 MXL 容器。清单放在旁边。以下示例假定当前工作目录仍为工具目录。

```sh
dart run bin/audit.dart --manifest /data/0700.json --out build/0700 /data/0700
```

递归扫描 .mxl、.musicxml、.xml，忽略扩展名大小写，跳过目录内的符号链接。不应将其他 XML 或解压后的 META-INF 放入待检目录。原始单文件上限为 32 MiB。MXL 另受核心限制，包括最多 256 项、解压总量 32 MiB、容器描述 256 KiB。扩展名为 .mxl 时要求实际 ZIP 容器。无清单也能扫描，但无法核对缺件、原图哈希分组和预期值。

同一命令可续查。每份解析结果先写临时文件再改名，键包含文件 SHA-256、显式路线、工具与核心源码摘要、依赖锁及 Dart 版本。每次仍读取原文件并计算哈希。清单比对、路径规则及重复分组始终重算，删掉的文件不会残留在新报告里。损坏的断点重新生成，解析失败也会缓存。加 `--fresh` 忽略断点。每个输出目录限一个写入进程。整个批次完成后写入 complete.json，记录数量及三张 CSV 的 SHA-256。中断、参数有误或写入失败时不要沿用旧报告。请按批次指定独立输出目录，保留人工记录的独立副本。

## 上传前验收

适用于已有的每小时 AI 识谱任务。此步骤仅检查本地文件。保留原任务的派单、逐小节原谱比对、演奏与渲染测试、上传规则和线上回读，不新增排程。

1. 按原任务顺序准备本轮最终文件。在仓库根目录将 `BATCH_DIR` 指向本轮专用目录。将待验收的 MXL 放在其 `candidates/` 子目录，允许按 ID 分目录。验收清单 `manifest.json` 只列这些候选，包含 batch 及 tracks。每首使用整数 id、相对路径 file、最终文件 sha256、原图 source.sha 及下文的音乐预期字段。未生成的派单仍要在原批次记录中保留原因。无候选时跳过验收，不上传。
2. 从仓库根目录运行以下命令。每批准备一次依赖，缓存齐备可用 `dart pub get --offline`。每次执行只读取本次命令实际生成的结果，确保输出目录不与别的批次共用。

```sh
set -eu
batch_dir=$(cd "${BATCH_DIR:?请指定本批目录}" && pwd)
cd tool/mxl_audit
dart pub get
rc=0
dart run bin/audit.dart --preflight --manifest "$batch_dir/manifest.json" \
  --out "$batch_dir/audit" "$batch_dir/candidates" || rc=$?
case "$rc" in
  0|1|2) test -s "$batch_dir/audit/complete.json" ;;
  *) exit "$rc" ;;
esac
```

3. 核对本轮 complete.json 的 batch、files、三张 CSV 摘要和 candidates。逐曲记录 id、file、sha256、status、issues。非整数 ID、文件名与 ID 不符、清单外文件在此模式下均为 BLOCK。退出码 1 或 2 表示要逐曲处理，不能以整批退出码代替逐曲判定。进程异常、报告不完整或批次不符时停止本轮上传，禁止用历史结果放行。
4. BLOCK 先修复。REVIEW 回到对应原图逐项复核，记录证据及处理结果，未能确认的留待人工。CHECKED 仍须完成原任务的其他检查。改谱后更新摘要和清单，以相同参数复跑整批，重算重复分组。按原队列顺序，仅对符合原上传条件的曲目操作，临上传再次核对 ID、文件路径及 SHA-256。禁止重复上传已处理曲目。
5. 将 complete.json 的汇总、逐曲结果、例外处理及所用 main SHA 记入原批次 JSON，保留三张 CSV 和 complete.json。区分机器检查、原谱复核与线上下载一致性。遇到阻断或未解决疑点，在原批次汇报中列出 ID 和原因。

## 读报告

| 文件 | 复核方法 |
| --- | --- |
| scores.csv | 每路径一行。按 status、issues 分派，sha256 绑定实际文件，pattern 供同谱排查。notes 含休止和倚音，attacks 是合并延音后的发声音符数。durationUs 和 firstBeatUs 为微秒。route 是实际访问顺序。 |
| issues.csv | 每条提示一行，保留 part、bar 和核心诊断名。bar 从 1 起算，包含弱起，与印刷小节号可能不同。核心原始异常中的 P1/0 等文本保留零基索引。 |
| bars.csv | 每书面小节一行。ticks 除以 ppq 得四分音符数。lead 是第一个有词声部的 part/staff/voice。lineOrder 给出歌词行序，斜线分行。harmonies 每项依次为 part、staff、小节内 tick、和弦文字，包含所有谱表。 |

CSV 使用 UTF-8 BOM、双引号转义和 CRLF。以公式符号开头的文本添加前置单引号。请将 ID 和哈希按文本导入。报告和断点含歌词，按原谱的权限保管。

| 批次退出码 | 最高级别 | 应对 |
| --- | --- | --- |
| 2 | BLOCK | 缺件、ID 冲突、哈希或字节数不符、坏包、解析或时间轴异常、无发声音符。隔离并定位，区分核心暂不支持和识谱错误。其他文件继续检查。 |
| 1 | REVIEW | 核心诊断、节拍疑点、歌词行未使用、与清单不一致、AI 存疑、额外文件、重复候选。逐项对照原谱。 |
| 0 | CHECKED | 本次规则未发现阻断或复核项。INFO 可包含标明的弱起、互补尾小节和无词。仍待人工判定。 |
| 64 / 74 | 未完成 | 参数、清单格式或空输入问题 / 文件系统或输出锁问题。修复后重跑。 |

## AI 交付约定

每批建议 20 首。保留独立派单表，列出原始 ID、图片或 PDF 位置及哈希。交付一个装有各首 MXL 的 ZIP 和同名 JSON。原件按 ID 归档，多页按页码排序，保留完整边缘。换版保留 ID 和修订号，历史版本单独存放。跨批去重时，把各批当前版本放在同一目录树下，合并 tracks 并给 file 加批次目录前缀。每次只对本次扫描集合分组。

- JSON 使用 UTF-8。根对象含 batch、runtime 和 tracks。runtime 记录实际可确认的模型、转换时间、工具版本及 Git SHA，未知项写明未知。每首至少给出 id、file、sha256。id 在批次内唯一，file 为相对扫描根目录的正斜线路径，必须唯一。sha256 是最终 MXL 的 64 位十六进制摘要。新交付以 `<id>.mxl` 命名，主谱为 UTF-8 MusicXML 4.0 score-partwise。现有 XML 回归样谱可直接读取。
- 每首附 source.sha、source.file 或 source.url、原件页码、bytes、title、key、meter、voices、measures、expectLyrics、lyricsByBar、barLengthsInSixteenths、visits、validation、uncertainties。source.sha 为原图、原 PDF 或固定多页原件包的 SHA-256。多页另附每页哈希和顺序。清单缺失该摘要会提示复核，工具不下载或重新计算原图摘要。
- 小节按书面顺序从 1 开始，含弱起。barLengthsInSixteenths 每项用十六分音符作单位。visits 列出逐次访问的小节序号。默认按谱内反复、分房和跳转演奏。仅在确定整曲按指定歌词行各唱一遍时传 verses，如 ["1","2"]。它会用 PerformancePlan.verses 覆盖谱内路线，最多 16 遍。没有指定时不会从歌词行数猜测反复次数。
- lyricLines 是全谱行号的去重字符串数组，按字典序排列。lyricsByBar 按第一个有词声部的排版行序给出每小节文字，缺行保留斜线空位。沿用既有批次的下划线空字位约定，核对文本时忽略清单中的下划线。保留标点和重复字，不由歌词长度推导音符数。expectLyrics 为 true 时要求路线中出现歌词。validation.harmonies 是可打印和弦标记总数，validation.playbackMicrosecondsAtDefaultTempo 为核心按谱面速度得到的微秒数，缺省速度 120。
- 每处不确定内容写入 uncertainties，注明 page、system、bar、part、tick、field、候选读法、采用值、原因。没有疑点才填空数组。原图缺页、模糊或旋律不可辨时退回补图，单独记录未交付 ID，禁止编造占位谱。可读谱例和人工登记空表见 [father.json](example/father.json) 与 [review.csv](example/review.csv)。

自动比对文件摘要、字节数、标题、节数、分节时值、指定歌词、路线、和弦数量和时间等已提供字段。旧清单可省略可选字段。清单不是独立的音乐真值，曲调、调号、拍号、署名、图像完整性、其他声部歌词及版式仍由人工核对。若整条记录和文件同时漏交，必须靠派单表发现。历史清单里的 verified、posted 等状态不会代替签收。

## 人工复核与返工

1. 负责人逐一核对派单表、文件、清单及原图摘要。每份 BLOCK 都要先解决。对核心不支持的记号，保留原谱，单独登记兼容性问题。不可为消除警告直接删音或删记号。
2. 校对员对每首先查曲名、调拍、弱起、首尾句、声部、段数与实际反复路线。逐一处理 REVIEW 和 AI 疑点。以 bars.csv 定位原图，逐节核对八度点、升降、减时线、附点、休止、连音、延唱、和弦偏移和歌词落字。逐段试听并对照简谱与五线谱预览，跳转前后和共用尾句要单独听。全量逐音核对前只登记已查范围。
3. 同 ID 冲突先分清版本。same-bytes 表示文件字节相同，same-source 表示清单声称原件相同。same-pattern 比较按声部顺序、相对时值和实际音高生成的书面音符指纹，忽略标题、歌词、和弦标记及演奏路线。不同词配同曲可能命中，移调、重排声部或错一个音可能漏掉。只给出候选，不合并或删除。
4. 建议首批全部逐节双人复核，以后第二人复核所有疑点、修订件及每批至少 10% 的其余曲目，按声部和复杂度抽取。抽中错音、漏节、错词或反复走错时，整批扩大为双人逐节复核。比例是工作安排建议，不能用于声称准确率。
5. 在独立的 review.csv 副本登记原图页行、小节、原读法、实测值、处理意见、复核人和时间。结论用 RETURN、ENGINE_LIMIT、ACCEPT_EXCEPTION 或 ACCEPT。例外必须有理由和第二人签名。返工后更新 MXL 摘要，保留前一版，重跑、复核受影响段和相邻连接处，记录 recheckSha256。只有负责人核对所有 ID、关闭疑点、签署对应版本后才进入待发布清单。工具不执行发布。

## 判读实例与边界

《父亲啊父亲》首小节为 240/480 个四分音符，首拍在 375 ms。默认 36.375 秒，显式两遍为 72.75 秒、124 个发声音符、96 拍。26 个和弦中 5 个不在小节开头。书面第 17 小节的 D 在 tick 0，Em 在 480。两遍样例仍报告 duplicate-lyric-number，需核对第 60 秒相邻两个“你”的来源。核心的 father_test.dart 还验证了这个切换点。

拍长按小节公共时钟与继承拍号比较，显式自由节奏跳过。首小节有 implicit 或编号 0 且不足拍才按弱起处理。拆分小节可能触发提示，单个声部被其他声部补齐的空缺也可能漏报。能解析和建立时间轴不保证音高、装饰、歌词、排版或录音一致。此工具没有识图、完整 XSD 验证、渲染或音频比对功能。
