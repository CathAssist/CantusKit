import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

const score = '''<score-partwise><part id="P"><measure number="1">
<attributes><divisions>1</divisions></attributes>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration>
<lyric number="1"><text>晨</text></lyric>
<lyric number="1"><text>晚</text></lyric></note>
</measure></part></score-partwise>''';
const manifest = 'META-INF/container.xml';
const path = 'scores/合唱.xml';

String container(String root) =>
    '''<container><rootfiles>
<rootfile full-path="$root"/><rootfile full-path="alternate.pdf"/>
</rootfiles></container>''';

Uint8List zip(Map<String, String> files) {
  final archive = Archive();
  files.forEach((name, text) => archive.add(ArchiveFile.string(name, text)));
  return ZipEncoder().encodeBytes(archive);
}

void main() {
  test('XML and MXL share tempo, lyrics, generated IDs and normalized XML', () {
    final expected = readMusicXmlDocument(score);
    for (final bytes in [
      utf8.encode('\ufeff$score'),
      zip({
        'other.xml': '<unrelated/>',
        manifest: container(path),
        path: score,
      }),
    ]) {
      final parsed = readMusicXmlDocumentBytes(bytes, defaultTempo: 72);
      expect(parsed.xml, expected.xml);
      expect(parsed.score.measures.single.tempo, 72);
      final plain = readMusicXmlBytes(bytes.toList(), defaultTempo: 90);
      expect(plain.measures.single.tempo, 90);
      expect(plain.notation.keys, expected.score.notation.keys);
      expect(plain.measures.single.notes.single.lyrics.keys, ['1', '2']);
    }
  });

  test('rejects truncated containers, missing entries and invalid paths', () {
    for (final bytes in [
      [0x50, 0x4b, 3, 4],
      zip({path: score}),
      zip({manifest: '<container/>'}),
      zip({manifest: container('missing.xml'), path: score}),
      zip({manifest: container('../score'), '../score': score}),
      zip({manifest: container('/score'), '/score': score}),
      zip({manifest: container(path), path: '<opus/>'}),
    ]) {
      expect(() => readMusicXmlBytes(bytes), throwsFormatException);
    }
  });

  test('limits entry count and container metadata before inflation', () {
    final files = {manifest: container(path), path: score};
    final many = zip({...files, for (var i = 0; i < 255; i++) 'img$i': 'x'});
    expect(() => readMusicXmlBytes(many), throwsFormatException);
    final large = zip({...files, manifest: container(path) + ' ' * 262144});
    expect(() => readMusicXmlBytes(large), throwsFormatException);
  });

  test('rejects inflated size claims, underreported sizes and bad CRCs', () {
    for (final (offset, value) in [(24, 32 * 1024 * 1024), (24, 1), (16, 0)]) {
      final bytes = zip({path: score, manifest: container(path)});
      final data = ByteData.sublistView(bytes);
      final directory = data.getUint32(bytes.length - 6, Endian.little);
      data.setUint32(directory + offset, value, Endian.little);
      expect(() => readMusicXmlBytes(bytes), throwsFormatException);
    }
  });
}
