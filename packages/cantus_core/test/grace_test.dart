import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

import '../../../testdata/support/grace_scores.dart';

const pitch = '<pitch><step>D</step><octave>4</octave></pitch>';
const quarter = '<note>$pitch<duration>4</duration></note>';
String xml(String body) => '''<score-partwise><part id="P"><measure>
  <attributes><divisions>4</divisions></attributes>
  $body</measure></part></score-partwise>''';

void main() {
  for (final entry in graceScores.entries) {
    final name = entry.key, ref = entry.value;
    test('$name preserves source IDs, repeats, clefs and total time', () {
      final source = File(
        '../../testdata/grace/$name.musicxml',
      ).readAsStringSync();
      final doc = readMusicXmlDocument(source);
      final score = doc.score;
      final bars = score.measures;
      final written = bars.expand((b) => b.notes).where((n) => n.length == 0);
      expect(bars, hasLength(ref.bars));
      expect(written, hasLength(ref.printed));
      expect(bars.expand((b) => b.clefChanges), hasLength(ref.clefs));
      expect(written.every((n) => score.notation[n.id]?.grace != null), isTrue);
      final roundTrip = readMusicXml(doc.xml);
      expect(roundTrip.notation.keys, orderedEquals(score.notation.keys));
      final t = Timeline(score);
      expect(t.duration.inMicroseconds, ref.micros);
      expect(t.events.where((e) => e.note.length == 0), hasLength(ref.played));
      expect(t.soundingNotes, hasLength(ref.attacks));
      for (final e in t.events.where((e) => e.note.length == 0)) {
        expect(e.end, greaterThan(e.start));
        expect(t.activeAt(e.start), contains(e));
        expect(t.activeAt(e.end), isNot(contains(e)));
        expect(t.visitAt(e.start)!.measure, e.measure);
      }
      if (name == 'ave-maria') {
        final sung = t.eventsInMeasure(10).where((e) => e.note.length == 0);
        expect(sung.map((e) => e.lyric), ['Sor', 'Fle', 'nei']);
        expect(sung.map(t.lyricLineOf), ['1', '2', '3']);
        for (final e in sung) {
          final main = t
              .activeAt(e.end)
              .singleWhere((n) => n.note.voice == e.note.voice);
          expect(e.lyricSourceId, main.note.id);
          expect(e.end - e.start, const Duration(milliseconds: 60));
        }
      }
    });
  }

  test(
    'borrow both sides, keep chord attacks, other voices and tempo intact',
    () {
      final score = readMusicXml(
        xml('''
    $quarter
    <note id="g"><grace slash="yes" steal-time-previous="20" steal-time-following="10"/>$pitch</note>
    <note id="gc"><grace/><chord/>$pitch</note>
    <note id="h"><grace/>$pitch</note>
    <sound tempo="60"/>
    $quarter<note><chord/>$pitch<duration>4</duration></note>
    <backup><duration>8</duration></backup>
    <note>$pitch<duration>4</duration><voice>2</voice></note>
    <note>$pitch<duration>4</duration><voice>2</voice></note>
    '''),
      );
      expect(score.measures.single.length, 8);
      expect(score.notation['g']!.grace!.slash, isTrue);
      final t = Timeline(score);
      expect(t.events.map((e) => e.start.inMilliseconds), [
        0,
        0,
        400,
        400,
        500,
        500,
        600,
        600,
      ]);
      expect(t.events.map((e) => e.end.inMilliseconds), [
        400,
        500,
        500,
        500,
        600,
        1500,
        1500,
        1500,
      ]);
      expect(t.duration.inMilliseconds, 1500);
    },
  );

  test(
    'a short host keeps three quarters of its time, a trailing grace borrows backwards',
    () {
      final t = Timeline(
        readMusicXml(
          xml('''
      <note><grace/>$pitch</note><note><grace/>$pitch</note>
      <note>$pitch<duration>1</duration></note>
      $quarter<note><grace/>$pitch</note>'''),
        ),
      );
      expect(t.events.map((e) => e.start.inMicroseconds), [
        0,
        15625,
        31250,
        125000,
        565000,
      ]);
      expect(t.events.last.end.inMicroseconds, 625000);
    },
  );

  test('a grace chord previews the principal syllable only once', () {
    final score = readMusicXml(
      xml("""
      <note id="g"><grace/>$pitch</note>
      <note><grace/><chord/><pitch><step>F</step><octave>4</octave></pitch></note>
      <note id="main">$pitch<duration>4</duration>
        <lyric><text>la</text><extend type="start"/></lyric></note>
      $quarter"""),
    );
    final control = CantusController(score);
    final first = control.at(Duration.zero);
    expect(first.audible, hasLength(2));
    expect(first.lyrics.single.note.id, 'g');
    for (final ms in [0, 60, 500]) {
      final word = control.at(Duration(milliseconds: ms)).lyrics.single;
      expect(word.lyricSourceId, 'main');
      expect(word.lyric, 'la');
    }
  });

  test('unsupported engraving is diagnosed, unsafe timing is rejected', () {
    final s = readMusicXml(
      xml('<note><grace/>$pitch<type>512th</type></note>$quarter'),
    );
    expect(s.diagnostics.single.feature, 'grace-type');
    expect(s.notation.values.first.type, 'eighth');
    for (final tag in ['<grace make-time="1"/>', '<cue/>']) {
      expect(
        () => readMusicXml(xml('<note>$tag$pitch</note>$quarter')),
        throwsUnsupportedError,
      );
    }
    expect(
      () => readMusicXml(
        xml('<note><grace/>$pitch<duration>1</duration></note>'),
      ),
      throwsFormatException,
    );
    expect(
      () => Timeline(
        readMusicXml(
          xml('<note><grace steal-time-previous="30"/>$pitch</note>$quarter'),
        ),
      ),
      throwsUnsupportedError,
    );
    expect(
      () => readMusicXml(
        xml(
          '$quarter<attributes><key><fifths>2</fifths></key></attributes>$quarter',
        ),
      ),
      throwsUnsupportedError,
    );
  });

  test(
    'clef inheritance follows tick order across a backup and stays staff-local',
    () {
      final s = readMusicXml(
        xml('''
      <attributes><staves>2</staves><clef><sign>G</sign></clef></attributes>
      $quarter$quarter<attributes><clef><sign>F</sign></clef></attributes>$quarter
      <backup><duration>8</duration></backup>
      <attributes><clef><sign>C</sign></clef></attributes>
      <note>$pitch<duration>8</duration><voice>2</voice></note>
      </measure><measure>$quarter'''),
      );
      final bar = s.measures.first;
      final v = s.voices.first;
      expect(
        [
          for (final tick in [0, 3, 4, 7, 8]) bar.staffAt(v, tick).clef!.sign,
        ],
        ['G', 'G', 'C', 'C', 'F'],
      );
      expect(bar.staffAt((part: 'P', staff: '2', voice: '1'), 8).clef, isNull);
      expect(s.measures.last.staffFor(v).clef!.sign, 'F');
      expect(Timeline(s).soundingNotes.map((n) => n.midi), everyElement(62));
    },
  );
}
