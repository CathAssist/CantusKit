import 'dart:io';
import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _Ink implements ScoreCanvas {
  final labels = <(String, Offset)>[];
  @override
  void drawText(TextPainter painter, Offset origin) =>
      labels.add((painter.text!.toPlainText(), origin));
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('hiding default tempo preserves an explicit initial words label', () {
    const source =
        '<score-partwise><identification><miscellaneous>'
        '<miscellaneous-field name="cantuskit:jianpu-source-unmarked-tempo">'
        'yes</miscellaneous-field></miscellaneous></identification>'
        '<part id="P"><measure><attributes><divisions>1</divisions></attributes>'
        '<direction><direction-type><words>♩ = 120</words></direction-type></direction>'
        '<note><rest/><duration>1</duration></note></measure></part></score-partwise>';
    final score = readMusicXml(source);
    final ink = _Ink();
    final view = JianpuView(score: score);
    JianpuSystemPainter(view.buildSystems(390, null).single).draw(ink);
    expect(view.header(390).showTempo, isFalse);
    expect(ink.labels.map((l) => l.$1), ['♩ = 120', '0']);
  });

  const xml =
      '''<score-partwise><part id="P"><measure><attributes><divisions>2</divisions></attributes>
 <direction><direction-type><words>间奏</words></direction-type><offset>2</offset></direction>
 <direction><direction-type><words>∨</words></direction-type></direction>
 <note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration>
 <notations><articulations><staccato/><accent placement="below"/><breath-mark/></articulations></notations>
 <lyric><text>字</text></lyric></note>
 <note><rest/><duration>2</duration></note>
 <direction><direction-type><words>间奏</words></direction-type><offset>-2</offset></direction>
 </measure></part></score-partwise>''';
  test('hidden words and the header tempo do not get a second label', () {
    const source =
        '''<score-partwise><part id="P"><measure><attributes><divisions>1</divisions></attributes>
      <direction><direction-type><words>♩ = 70</words></direction-type><sound tempo="70"/></direction>
      <direction print-object="no"><direction-type><words>hide</words></direction-type></direction>
      <direction><direction-type><words>show</words></direction-type></direction>
      <note><rest/><duration>1</duration></note></measure></part></score-partwise>''';
    final score = readMusicXml(source);
    final ink = _Ink();
    JianpuSystemPainter(
      JianpuLayout(score, width: 390).systems.single,
    ).draw(ink);
    expect(ink.labels.map((l) => l.$1), ['show', '0']);
    expect(score.measures.first.tempo, 70);
  });
  for (final staff in [false, true]) {
    test('simultaneous words respect voice selection staff=$staff', () {
      String part(String id, String text) =>
          '<part id="$id"><measure><attributes><divisions>2</divisions></attributes>'
          '<direction><direction-type><words>间</words><words>奏</words></direction-type><offset>1</offset></direction>'
          '<note><rest/><duration>2</duration><voice>1</voice></note>'
          '<direction><direction-type><words>$text</words></direction-type><offset>-1</offset><voice>1</voice><staff>1</staff></direction>'
          '</measure></part>';
      final s = readMusicXml(
        '<score-partwise>${part("P", "A")}${part("Q", "B")}</score-partwise>',
      );
      for (final solo in [true, false]) {
        final voices = solo ? {(part: 'P', staff: '1', voice: '1')} : null;
        final ink = _Ink();
        if (staff) {
          StaffSystemPainter(
            StaffLayout(s, width: 390, voices: voices).systems.single,
          ).draw(ink);
        } else {
          JianpuSystemPainter(
            JianpuLayout(s, width: 390, voices: voices).systems.single,
          ).draw(ink);
        }
        final labels = ink.labels.where((l) => ['间奏', 'A', 'B'].contains(l.$1));
        expect(
          labels.map((l) => l.$1),
          unorderedEquals(['间奏', 'A', if (!solo) 'B']),
        );
        expect(labels.map((l) => l.$2.dy).toSet(), hasLength(solo ? 2 : 3));
      }
    });
    test('native D.S. labels and tremolo appear once staff=$staff', () {
      final score = readMusicXml(
        File('../../testdata/support/navigation.musicxml').readAsStringSync(),
      );
      expect(score.diagnostics, isEmpty);
      expect(Timeline(score).visits.map((v) => v.measure), [0, 1, 2, 0, 1, 3]);
      final ink = _Ink();
      if (staff) {
        for (final r in StaffLayout(score, width: 240).systems) {
          StaffSystemPainter(r).draw(ink);
        }
      } else {
        for (final r in JianpuLayout(score, width: 240).systems) {
          JianpuSystemPainter(r).draw(ink);
        }
      }
      for (final text in [
        'Segno',
        'To Coda',
        'D.S. al Coda',
        'Coda',
        'Interlude',
        '\ue221',
        '\ue4a0',
        '\ue4a2',
        '\ue4ce',
      ]) {
        expect(
          ink.labels.where((l) => l.$1 == text),
          hasLength(1),
          reason: text,
        );
      }
    });
    test(
      'words use printed offsets, articulation glyphs remain distinct staff=$staff',
      () {
        final s = readMusicXml(xml);
        final ink = _Ink();
        final ScoreSystem row;
        if (staff) {
          final r = StaffLayout(s, width: 390).systems.single;
          StaffSystemPainter(r).draw(ink);
          row = r;
        } else {
          final r = JianpuLayout(s, width: 390).systems.single;
          JianpuSystemPainter(r).draw(ink);
          row = r;
        }
        final labels = ink.labels.map((l) => l.$1);
        expect(labels, containsAll(['间奏', '∨', '\ue4a2', '\ue4a1', '\ue4ce']));
        final at = ink.labels.singleWhere((l) => l.$1 == '间奏').$2;
        expect(
          at.dx,
          closeTo(
            row.hits.firstWhere((h) => h.note.pitch == null).rect.center.dx,
            3,
          ),
        );
        expect(
          at.dy,
          lessThan(row.hits.firstWhere((h) => h.lyricLine != null).rect.top),
        );
        expect(s.diagnostics, isEmpty);
      },
    );
  }
}
