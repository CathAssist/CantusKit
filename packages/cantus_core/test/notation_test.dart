import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

void main() {
  test('notation snapshots lazy inputs in a single pass', () {
    var reads = 0;
    Iterable<String> instruments() sync* {
      reads++;
      yield 'voice-$reads';
    }

    final notation = NoteNotation(instrumentIds: instruments());
    expect(reads, 1);
    expect(notation.instrumentIds, ['voice-1']);
    expect(() => notation.instrumentIds.clear(), throwsUnsupportedError);
    expect(() => notation.beams.clear(), throwsUnsupportedError);
  });

  final morning = File('example/morning.musicxml').readAsStringSync();

  test(
    'part catalogue, MIDI and effective staff attributes survive import',
    () {
      final score = readMusicXml(morning);
      expect(score.title, '晨光 · 测试曲');
      expect(score.parts.keys, ['PS', 'PA', 'PT', 'PB', 'POrg']);
      final organ = score.parts['POrg']!;
      expect(organ.name, 'Org');
      expect(organ.abbreviation, 'Org');
      final instrument = organ.instruments['IOrg']!;
      expect(instrument.name, 'Church Organ');
      expect((instrument.channel, instrument.program), (5, 20));
      expect(score.voices, hasLength(5));
      expect(score.lyricLines[score.voices.first], {'1', '2'});
      expect(score.lyricLines[score.voices.last], isEmpty);
      final attributes = score.measures.last.staffFor(score.voices.first);
      expect(attributes.key, (fifths: -1, mode: 'major'));
      expect(attributes.clef, (sign: 'G', line: 2, octaveChange: 0));
      expect((attributes.time!.beats, attributes.time!.beatType), (4, 4));
      expect(score.notation['S0']!.type, 'quarter');
      expect(score.notation['S0']!.syllables['1']!.single.syllabic, 'single');
      expect(
        score.notation.values.where((n) => n.chordRootId == 'Org0'),
        hasLength(2),
      );
      expect(score.diagnostics, isEmpty);
      expect(() => score.parts.clear(), throwsUnsupportedError);
      expect(
        () => score.lyricLines[score.voices.first]!.add('5'),
        throwsUnsupportedError,
      );
    },
  );

  test('XML for renderers gets matching, stable, collision-free note IDs', () {
    final source = morning.replaceFirst('id="S0"', 'id="ck_p4_m0_n1"');
    final doc = readMusicXmlDocument(source);
    expect(doc.score.notation, hasLength(77));
    expect(doc.score.notation.keys, readMusicXml(source).notation.keys);
    expect(doc.score.notation.keys, readMusicXml(doc.xml).notation.keys);
    expect(doc.xml, contains('id="ck_p4_m0_n1_"'));
    expect(doc.xml, contains('id="Org0"'));
    expect(
      () => readMusicXml(morning.replaceFirst('id="S0"', 'id="S1"')),
      throwsFormatException,
    );
  });

  test('recovered lyric numbers preserve later labels and their metadata', () {
    final doc = readMusicXmlDocument("""
    <score-partwise><part id="P"><measure>
      <attributes><divisions>1</divisions></attributes>
      <note id="n"><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration>
      <lyric number="1"><text>A</text></lyric>
      <lyric number="1" time-only="3"><text>B</text><extend/></lyric>
      <lyric number="2"><text>C</text></lyric></note>
    </measure></part></score-partwise>""");
    expect(doc.score.diagnostics.single.feature, 'duplicate-lyric-number');
    for (final score in [doc.score, readMusicXml(doc.xml)]) {
      final lines = score.measures.single.notes.single.lyrics;
      expect(lines.keys, ['1', '3', '2']);
      expect(lines['2']!.text, 'C');
      expect(lines['3']!.passes, {3});
      expect(lines['3']!.extend, 'start');
      expect(score.notation['n']!.syllables['3']!.single.text, 'B');
    }
  });

  test(
    'staff-specific attributes, inherited key and written vs sounding pitch',
    () {
      final s = readMusicXml("""
    <score-partwise><movement-title>Duet</movement-title>
      <identification><creator type="composer">A</creator></identification>
      <part id="P"><measure number="0" implicit="yes">
        <attributes><divisions>1</divisions><key><fifths>2</fifths></key>
          <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef>
          <clef number="2"><sign>F</sign><line>4</line></clef>
          <transpose number="2"><diatonic>-1</diatonic><chromatic>-2</chromatic>
            <octave-change>-1</octave-change></transpose></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><staff>1</staff></note>
        <backup><duration>1</duration></backup>
        <note><pitch><step>D</step><alter>0.5</alter><octave>4</octave></pitch><duration>1</duration><staff>2</staff></note>
      </measure>
      <measure number="1"><attributes><key number="1"><fifths>-3</fifths></key></attributes>
        <note><rest/><duration>4</duration></note></measure>
      </part></score-partwise>""");
      expect(s.title, 'Duet');
      expect(s.creators.single, (type: 'composer', name: 'A'));
      expect(s.parts['P']!.name, 'P');
      final first = s.measures.first, last = s.measures.last;
      expect((first.number, first.implicit, first.length), ('0', true, 1));
      expect(s.voices, hasLength(2));
      expect(first.staffFor(s.voices.first).key!.fifths, 2);
      expect(last.staffFor(s.voices.first).key!.fifths, -3);
      expect(last.staffFor(s.voices.last).key!.fifths, 2);
      expect(last.staffFor(s.voices.last).clef!.sign, 'F');
      final bass = first.notes.singleWhere((n) => n.voice.staff == '2');
      expect(bass.pitch!.step, 'D');
      expect(first.soundingMidi(bass), 48.5);
      expect(
        first.soundingMidi(
          first.notes.singleWhere((n) => n.voice.staff == '1'),
        ),
        60,
      );
      expect(last.soundingMidi(last.notes.single), isNull);
    },
  );

  test('duration, engraving, ties, slurs and syllables remain independent', () {
    final s = readMusicXml("""
    <score-partwise><part id="P"><measure>
    <attributes><divisions>3</divisions></attributes>
    <direction><direction-type><dynamics><mf/></dynamics></direction-type>
      <voice>a</voice><sound dynamics="85"/></direction>
    <note id="N" dynamics="90"><pitch><step>F</step><alter>1</alter><octave>4</octave></pitch>
    <duration>1</duration><tie type="start" time-only="1, 3"/><instrument id="I"/><voice>a</voice>
    <type>eighth</type><dot/><accidental>sharp</accidental>
    <time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes></time-modification>
    <stem>up</stem><beam number="1">begin</beam>
    <notations><tied type="start"/><slur type="start" number="2"/><tuplet type="start"/></notations>
    <lyric number="a"><syllabic>end</syllabic><text>ri</text><text>a</text>
    <elision>‿</elision><syllabic>begin</syllabic><text>in</text><extend/></lyric>
    </note></measure></part></score-partwise>""");
    final bar = s.measures.single;
    expect((bar.length, s.ticksPerQuarter), (1, 3));
    expect(bar.dynamics.single.symbol, 'mf');
    expect(bar.dynamics.single.percent, 85);
    expect(bar.dynamics.single.voice, 'a');
    final n = s.notation['N']!;
    expect(n.instrumentIds, ['I']);
    expect(
      (n.type, n.dots, n.stem, n.accidental, n.dynamics),
      ('eighth', 1, 'up', 'sharp', 90),
    );
    expect(n.beams.single, (number: 1, value: 'begin'));
    expect((n.timeModification!.actual, n.timeModification!.normal), (3, 2));
    expect(n.ties.single.passes, {1, 3});
    expect(n.tied.single.type, 'start');
    expect(n.slurs.single, (number: 2, type: 'start'));
    expect(n.tuplets.single.type, 'start');
    expect(n.syllables['a']!.first.text, 'ria');
    expect(n.syllables['a']!.last.elision, '‿');
    expect(bar.notes.single.lyrics['a']!.extend, 'start');
    expect(Timeline(s).events.single.lyric, 'ria‿in');
  });

  test('beat groups cover empty columns and preserve actual bar duration', () {
    Score held(String beats, int unit) => readMusicXml(
      """
      <score-partwise><part id="P"><measure><attributes><divisions>1</divisions>
      <time><beats>$beats</beats><beat-type>$unit</beat-type></time></attributes>
      <note><rest/><duration>3</duration></note></measure></part></score-partwise>""",
    );
    final simple = held('3', 4), compound = held('6', 8);
    expect(simple.columns(0, 300).keys, [0, 1, 2, 3]);
    expect(compound.columns(0, 300).keys, [0, 3, 6]);
    expect(Timeline(simple).duration, Timeline(compound).duration);
    expect(held('2+4', 8).columns(0, 300).keys, [0, 2, 6]);
  });
}
