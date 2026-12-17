# CantusKit 乐谱工作台

这个 Flutter 示例支持 Windows、macOS、Linux 原生窗口和 Web。拖入一份可信的 `.musicxml`、`.xml` 或 `.mxl` 文件，也可以点击「导入乐谱」选择文件，或点击「从链接导入」（窄屏为链接图标）粘贴 HTTP(S) 乐谱直链。应用自动解析、排版并建立播放时间轴。本地文件不会上传，点击播放才出声。导入失败会显示原因并保留原谱。

## 用链接直接打开乐谱

Web 版在启动时读取 `mxl` 参数。将乐谱直链作为一个完整的参数值编码，尤其是带签名、`&` 或 `+` 的地址。

```js
const demo = new URL('https://cathassist.github.io/CantusKit/');
demo.searchParams.set('mxl', 'https://example.org/score.mxl?id=123&version=2');
window.location.href = demo.href;
```

不传参数时仍打开默认示例。链接无效时页面会提示错误，下载失败时可点击「重试」。乐谱服务器需允许跨域读取，GitHub Pages 请使用 HTTPS 直链。页面地址会留在浏览器历史记录中，分享时请使用公开链接。

## 运行

需要 Flutter 3.47+ 和 Dart 3.13+。先在对应系统安装 Flutter 桌面工具链，用 `flutter doctor` 检查。五份示例乐谱随 [assets/scores/](assets/scores/) 目录一起打包，独立于引擎测试数据。

| 平台 | 运行命令 | 环境准备 |
| --- | --- | --- |
| Windows x64 | `flutter run -d windows` | 开启开发者模式，安装 Visual Studio 的「使用 C++ 的桌面开发」。首次构建会下载 PDFium。 |
| macOS 12+ | `flutter run -d macos` | 安装 Xcode 并完成首次启动。播放器使用系统 Audio Unit。应用沙箱允许打开和保存用户选择的文件。 |
| Linux | `flutter run -d linux` | 需 GTK 3 构建工具，首次构建会下载 PDFium。Debian / Ubuntu 可安装 `clang cmake ninja-build pkg-config libgtk-3-dev`。 |
| Web | `flutter run -d chrome --release --no-web-resources-cdn` | 安装 Chrome。 |

从仓库根目录执行下面两行，再执行表中对应平台的一条运行命令。需要发布构建时，在对应主机上使用 `flutter build windows`、`flutter build macos` 或 `flutter build linux`。Windows 和 Linux 分发时需保留整个产物目录。

```sh
cd demo
flutter pub get
```

也可以用静态服务器运行构建产物。在 `demo/` 中执行以下命令，然后访问 <http://127.0.0.1:4173/>。已有构建产物时只需运行第二行。

```sh
flutter build web --no-web-resources-cdn
python3 -m http.server 4173 --bind 127.0.0.1 --directory build/web
```

## macOS 签名安装包

从**仓库根目录**运行 [打包脚本](../tool/package_demo_macos.sh)。首次配置完成后，每次发布只需一条命令。

```sh
tool/package_demo_macos.sh
```

成功后在 `build/demo-macos/` 取用 `CantusKit-<版本>-<构建号>-macOS-<架构>-signed.dmg` 和同名的 `.sha256` 文件。双击 DMG，将 CantusKit 拖到「应用程序」。架构取自实际可执行文件，`arm64` 适用于 Apple Silicon。版本取自应用的 Info.plist，构建号默认使用当前 Git 提交总数。浅克隆、同一提交重复发版或需要指定编号时，可用 `BUILD_NUMBER=18 tool/package_demo_macos.sh`。同版本、构建号和架构的成品在验证成功后会被替换。

### 首次配置

1. 打包用的 Mac 需要支持 `diskutil image` 和 `syspolicy_check`，安装完整 Xcode、Flutter、Git 和 Python 3.11+。脚本在 `build/demo-macos/venv/` 内安装固定版本的 dmgbuild 及其依赖。签名时间戳和 Apple 公证需要联网。
2. 在「钥匙串访问 → 登录」中确认团队的 **Developer ID Application** 证书及配套私钥可用。用 `security find-identity -v -p codesigning` 核对。缺少本地证书时，请账户持有人按 [Apple 的证书申请指南](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) 在这台 Mac 上生成证书请求并安装签发的证书。仅有云托管证书时，本地 `codesign` 无法直接签署 DMG。
3. 登录 [Apple 账户](https://account.apple.com/)，在「登录和安全 → App 专用密码」中[生成专用密码](https://support.apple.com/zh-cn/102654)。将下方示例邮箱替换为该团队的 Apple 账户邮箱，在终端执行一次。出现密码提示后粘贴专用密码并按回车，输入时不会显示字符。

```sh
tool/package_demo_macos.sh --setup-notary you@example.com
```

Apple 的 `notarytool` 验证后会把凭据保存到本机登录钥匙串的 **`CantusKit-Kenahan`** 配置中。相同 Mac 用户下重复打包会自动读取。换电脑、切换 Mac 用户或专用密码失效时，重新执行上面的配置命令。不要把密码填进脚本、命令参数或仓库。若系统询问钥匙串访问权限，请先核对请求程序和签名身份。

默认团队为 Kenahan（Beijing Canaan Technology Co., Ltd.，`9N2X3NEXD7`）。切换团队时，配置和打包都要同时指定 `MACOS_TEAM_ID` 和独立的 `NOTARY_PROFILE`。脚本会阻止其他团队使用或覆盖 `CantusKit-Kenahan`。同一团队有多张可用证书时，用 `MACOS_SIGN_IDENTITY` 指定目标证书的 40 位 SHA-1 指纹。

### 构建、验证与恢复

脚本使用当前工作区的源码，在 `demo/` 下获取依赖、静态分析、运行测试并执行 macOS Release 构建。在独立目录里先签署内嵌框架，再按 `Release.entitlements` 签署应用并启用强化运行时。应用公证通过并附加票据后，脚本生成带「应用程序」快捷方式的 DMG，再为镜像签名、公证并附加票据。最后校验签名、Gatekeeper、磁盘校验和、安装窗口、样谱、字体与原生音频库。这个流程只向 Apple 提交公证，不会发布到 App Store。

若提交后网络中断，使用终端输出的实际 `run.*` 目录继续。脚本会读取已保存的提交编号并跳过已附票据的步骤。应用和 DMG 的公证票据都有效时，复验无需签名私钥和公证凭据。复验会对照当前源码中的资源，若已更新源码，请直接运行不带参数的命令重新构建。

```sh
tool/package_demo_macos.sh --resume build/demo-macos/run.XXXXXX
```

Apple 拒绝时查看该目录的 `app.log.json` 或 `dmg.log.json`，修复后重新构建。可在成品目录执行 `shasum -a 256 -c 文件名.dmg.sha256` 核对下载的文件。

## 试用

| 操作 | 可以观察到的结果 |
| --- | --- |
| 切换简谱和五线谱，用加减按钮或双指缩放 | 重新换行，播放位置不变。点百分比恢复原始大小，点靶心定位当前小节。 |
| 在「声部 → 歌词与谱面」选择「自动」「共享歌词」或「分声部」 | 简谱、五线谱和 PDF 使用同一设置。共享歌词按可见的跟唱声部或首个有歌词的可见声部对齐。 |
| 在「声部 → 歌词与谱面」切换「播放时自动滚动」 | 默认开启。浅绿色标出当前小节，竖线跟随播放进度。关闭后可手动翻谱，高亮继续更新。重新开启会定位到当前谱行。 |
| 点音符、歌词或延音横线，拖动进度条，切换前后小节 | 按实际演唱顺序定位。没有安排的歌词行会给出提示。时间栏使用原谱时间。 |
| 在「声部」点击眼睛、M、S，调整音量和跟唱声部 | 显示、混音、跟唱相互独立。允许多个独奏，静音优先。窄屏从谱面右上角的调节图标打开面板。 |
| 在「声部」顶部打开「节拍器」，拖动旁边的音量滑块 | 默认关闭，首次开启音量为 60%。每小节首拍加重，6/8 按两大拍走。随变速、反复和定位同步，开关保留音量和播放位置。总音量控制节拍声，声部静音或独奏不影响它。 |
| 点击声部名下方的音色，修改混响、倍速或移调 | 每个声部可跟随原谱或单独选择钢琴或合唱。移调以半音为单位。简谱八度只改变数字上下的点。 |
| 在「路线」选择按谱反复或自选顺序 | 可固定歌词、按段走完整曲，或反复添加起止小节和歌词行，调整次序、复用尾句。点「应用并回到起点」替换路线。下方可跳到任意一次小节访问。 |
| 打开「详情」 | 查看导入诊断、原谱乐器、事件与起音数、速度、和弦、当前音符 ID、记谱、MIDI 音高和歌词来源。 |
| 「导出 → 打印乐谱」 | 打开系统或浏览器的打印窗口。部分移动浏览器会先打开或下载 PDF。 |
| 「导出 → 导出乐谱 PDF」 | 导出整份书面乐谱。桌面版选择保存位置，Web 版直接下载。 |
| 「导出」中的 WAV 和 MusicXML | 保存包含当前路线、声部混音、倍速和移调的立体声 WAV，或保存补齐音符 ID、修正重复歌词行号的 MusicXML。练习用的节拍声不写入导出文件。桌面版弹出系统另存为窗口，Web 版使用浏览器下载。 |

带 D.C. 和 Fine 的原谱直接使用「路线 → 按谱反复」。通常从曲末回到开头，唱到 Fine 结束。若答句只有一行歌词，Fine 之后全是自由节奏并有多段歌词，工作台会先唱答句，再按行演唱，每段后回到答句。也可用「固定歌词」只唱其中一段。自由节奏处按原谱时值播放，长音下的整句一起高亮，节拍器暂时静音。返回答句时恢复原来的节拍器设置。

启动时默认打开《上主自会照料》。在「示例乐谱」中还可选择《将临期答唱咏》《四旬期·领主咏（一）》《我已经战胜了世界中文版合唱谱》和《贝多芬-致爱丽丝》。

## 实现与边界

- [桌面版](lib/desktop.dart)使用 desktop_drop 和 file_selector，[Web 版](lib/browser.dart)使用浏览器 File API。一次读取一份不超过 10 MiB 的乐谱。支持范围遵循[引擎说明](../README.md#musicxml-scope)。
- [链接导入](lib/score_link.dart)直接下载乐谱，限 10 MiB、30 秒。链接无需扩展名，响应应为 UTF-8 MusicXML 或 MXL。请使用可信的乐谱直链，网页分享地址、需要额外登录的链接可能无法使用。Web 版跨站下载需要源站允许 CORS，HTTPS 页面请使用 HTTPS 链接。下载失败后可点击「重试」，链接不会持久保存。MXL 与普通 XML 共用解析和导出流程，规范化导出仍为未压缩的 MusicXML。
- [工作台](lib/workspace.dart)用同一份 Score、当前控制器的 Timeline 和位置通知驱动 JianpuView 与 StaffView。切换谱式、可见声部或歌词排法不会重启播放器。
- [打印与 PDF](lib/score_pdf.dart)共用 A4 纵向排版，按整组谱行分页，保留当前谱式、可见声部、歌词排法、和弦开关及简谱八度。纸面字号独立于屏幕缩放，单声部字号较大。按书面顺序输出，不展开演唱路线，不含播放高亮或控制栏。谱线和连线使用矢量路径，文字和音乐符号只嵌入用到的字形。标题、署名和歌词保留为可选文字，跨音符或多行歌词的连续搜索受阅读器排字顺序影响。超出字体子集的字符单独用系统回退字形生成小图，显示取决于本机可用字体，这些字无法搜索或复制。
- [合成](lib/synth.dart)从 `package:cantus_playback/cantus_synthesis.dart` 使用 CantusRenderer 和 renderWave。音色菜单从播放库的 `BuiltInTone.values` 读取。预览和导出共用默认音色库，钢琴为 1 号，合唱为 53 号，使用 MuseScore General 的 Choir Aahs 立体声采样。合唱的 15 组音区采样随库提供，分发保留[音源许可](../packages/cantus_playback/NOTICES)。未注册的编号回退到钢琴。和弦标记只用于显示。
- [播放](lib/playback.dart)使用 `CantusPlayer` 实时合成 44.1 kHz 立体声，所有声部和练习节拍共用一个时钟。预览按需读取短音频块，桌面最多预缓冲 100 毫秒，Web 最多 500 毫秒。已播放的音频块可释放，乐谱、时间轴和音色缓存仍占用内存。预览不受整曲 WAV 大小限制。导出 WAV 仍限制为 128 MiB。
- 桌面端使用 [cantus_playback](../packages/cantus_playback/) 的内置输出。macOS 使用 Audio Unit，Windows 和 Linux 使用随包提供的 miniaudio。Web 通过 [Web Audio API](lib/web_output.dart) 连续调度音频块。高亮跟随实际消费的帧数，缓冲耗尽时停留在最后播放的位置。扬声器或蓝牙设备的额外延迟需另行测量。
- 拖动进度时暂停输出，松手后按原播放状态从新位置继续。变速、移调、音色或混响改变时从当前位置重新合成。音量、静音、独奏和节拍器开关在下一块音频生效。
- 桌面中文使用系统字体，简谱数字使用 Noto Sans 的精简西文子集。Web 和 PDF 使用 [Noto Sans CJK SC 常用字子集](../packages/cantus_pdf/assets/OFL.txt)。五线谱使用 Bravura，打印使用由它生成并另行命名的 CantusMusic 子集。

## 验证

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
flutter build web --no-pub --no-web-resources-cdn
```

在 `demo/` 下运行 `CHROME_EXECUTABLE="$PWD/tool/test_chrome.sh" flutter test --no-pub --platform chrome test/web_playback.dart`，可在静音 Chrome 中检查高亮、停顿、定位、变速和重播。

测试覆盖五份内置样谱、桌面拖放、导入限制、长谱播放、取消与队列释放、路线与歌词、音色和 WAV、两种谱式、PDF 分页及窄屏交互。设备音频延迟需另外实测。

用本地长谱检查实际输出时，可把 MXL 的 Base64 数据放入临时 JSON 的 `TEST_MXL` 字段，在 macOS 运行 `flutter test --no-pub --dart-define-from-file=/path/to/score.json test/long_score.dart`。Web 版沿用上述 Chrome 启动器并加 `--platform chrome`。测试要求原速立体声 PCM 超过 128 MiB，抽查开头、中点、尾声和重播。临时 JSON 和乐谱无需提交。

### 重新生成打印字体

日常构建直接使用仓库中的 TTF。更新字表时，用 FontTools 4.69.1 执行
`python3 ../packages/cantus_pdf/tool/pdf_fonts.py /path/to/NotoSansCJKsc-Regular.otf`。
[官方 Noto Sans CJK SC 2.004](https://github.com/notofonts/noto-cjk/blob/main/Sans/OTF/SimplifiedChinese/NotoSansCJKsc-Regular.otf)
只在生成时使用。脚本核对 SHA-256，保留 GB 2312、拉丁字符、标点、符号和内置乐谱用字。
音乐字体从展示包原有的 [Bravura](../packages/cantus_flutter/assets/bravura/OFL.txt) 生成。
用 `flutter test --no-pub test/bundled_pdf_test.dart` 核对两种谱式。Web 版在浏览器打开构建产物，通过「导出 → 导出乐谱 PDF」检查下载结果。
