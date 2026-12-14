# 倚音与小节内换谱号

四份 MusicXML 的 `rights` 均标明 OpenScore CC0。前三份从 [OpenScore Lieder](https://github.com/OpenScore/Lieder) 的 MXL 容器中按原字节提取，最后一份取自公开镜像。仅修改文件名，保留所有音符、连线与谱号。参见 [OpenScore 说明](https://fourscoreandmore.org/openscore/) 和 [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/)。

| 原谱下载 | 本地文件 | 书面倚音 | 按谱反复后的倚音 | 小节内换谱号 |
| --- | --- | ---: | ---: | ---: |
| [舒伯特《圣母颂》D.839](https://raw.githubusercontent.com/OpenScore/Lieder/refs/heads/main/scores/Schubert%2C_Franz/Op.52/6_Ellens_Gesang_III%2C_D.839_%28Ave_Maria%29/lc6389103.mxl) | [ave-maria.musicxml](ave-maria.musicxml) | 6 | 18 | 1 |
| [勃拉姆斯《摇篮曲》Op.49 No.4](https://raw.githubusercontent.com/OpenScore/Lieder/refs/heads/main/scores/Brahms%2C_Johannes/5_Lieder%2C_Op.49/4_Wiegenlied/lc5701612.mxl) | [wiegenlied.musicxml](wiegenlied.musicxml) | 3 | 6 | 0 |
| [舒伯特《小夜曲》D.957 No.4](https://raw.githubusercontent.com/OpenScore/Lieder/refs/heads/main/scores/Schubert%2C_Franz/Schwanengesang%2C_D.957/04_St%C3%A4ndchen/lc5004835.mxl) | [staendchen.musicxml](staendchen.musicxml) | 10 | 18 | 0 |
| [贝多芬《致爱丽丝》WoO 59](https://raw.githubusercontent.com/sightreader/sheet-music/master/Beethoven%20-%20Bagatelle%20No.%2025%20%28Fur%20Elise%29.musicxml) | [fuer-elise.musicxml](fuer-elise.musicxml) | 3 | 3 | 5 |

在三个包中分别运行 `test/grace_test.dart`。计数和时长使用谱内反复及默认速度，未指定倚音借时比例的曲目使用引擎默认值。

用工作台手动检查时，可定位到《小夜曲》第 21 小节，观察人声与钢琴的两组倚音。《致爱丽丝》有弱起，原谱标号 13 的左手先后两次写出 E4，中途从低音谱号切换到高音谱号，发声音高不变。
