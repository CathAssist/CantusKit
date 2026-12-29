import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

Score _score(String marks) => readMusicXml('''<score-partwise>
<part id="P"><measure><attributes><divisions>1</divisions></attributes>
<note id="n"><rest/><duration>2</duration>$marks</note>
</measure></part></score-partwise>''');

void main() {
  test('an off-bar text offset does not invalidate the music or source XML', () {
    const direction =
        '<direction><direction-type><words>rit.</words></direction-type><offset>-1</offset></direction>';
    final doc = readMusicXmlDocument(
      '<score-partwise><part id="P"><measure>'
      '<attributes><divisions>1</divisions></attributes>$direction'
      '<note><rest/><duration>1</duration></note></measure></part></score-partwise>',
    );
    expect(doc.xml, contains(direction));
    expect(doc.score.measures.single.words, isEmpty);
    expect(doc.score.diagnostics.single, (
      part: 'P',
      measure: 0,
      feature: 'words-offset',
    ));
    expect(Timeline(doc.score).duration, const Duration(milliseconds: 500));
  });

  test('written marks keep order, placement and duration', () {
    final score = _score('''
      <notations><fermata/><ornaments><inverted-mordent/>
      <turn placement="below"/><trill-mark/></ornaments></notations>
      <notations><fermata type="inverted">square</fermata></notations>
      <notations print-object="no"><fermata/></notations>''');
    final marks = score.notation['n']!.marks;
    expect(marks, [
      (kind: NoteMarkKind.fermata, below: false),
      (kind: NoteMarkKind.invertedMordent, below: false),
      (kind: NoteMarkKind.turn, below: true),
      (kind: NoteMarkKind.trill, below: false),
      (kind: NoteMarkKind.longFermata, below: true),
    ]);
    expect(() => marks.clear(), throwsUnsupportedError);
    expect(score.diagnostics, isEmpty);
    expect(
      Timeline(score).events.single.end,
      Timeline(_score('')).events.single.end,
    );
  });

  test('tenuto defaults above and respects placement and visibility', () {
    final score = _score(
      '''
      <notations><articulations><tenuto/><tenuto placement="below"/>
      </articulations></notations>
      <notations print-object="no"><articulations><tenuto/></articulations></notations>''',
    );
    expect(score.diagnostics, isEmpty);
    expect(score.notation['n']!.marks, [
      (kind: NoteMarkKind.tenuto, below: false),
      (kind: NoteMarkKind.tenuto, below: true),
    ]);
  });

  test('single tremolo is printed without guessing extra attacks', () {
    final doc = readMusicXmlDocument('''<score-partwise><part id="P">
    <measure><attributes><divisions>1</divisions></attributes>
    <direction><direction-type><words>rit.</words></direction-type></direction>
    <direction><direction-type><wedge type="crescendo"/></direction-type></direction>
    <direction><direction-type><dynamics><p/></dynamics></direction-type></direction>
    <note id="n"><pitch><step>D</step><octave>4</octave></pitch>
    <duration>2</duration><type>half</type>
    <notations><ornaments><tremolo type="single">2</tremolo></ornaments></notations></note>
    <direction><direction-type><wedge type="stop"/></direction-type></direction>
    <direction><direction-type><words>a tempo</words></direction-type></direction>
    </measure></part></score-partwise>''');
    final s = doc.score;
    expect(doc.xml, contains('<tremolo type="single">2</tremolo>'));
    expect(s.notation['n']!.marks.single.kind, NoteMarkKind.tremolo2);
    expect(s.diagnostics.map((d) => d.feature), ['wedge']);
    expect(s.measures.single.words.map((w) => w.text), ['rit.', 'a tempo']);
    expect(s.measures.single.dynamics.single.symbol, 'p');
    expect(s.measures.single.tempoChanges, isEmpty);
    expect(Timeline(s).soundingNotes.single.end, const Duration(seconds: 1));
  });

  test('unsupported tremolo and articulation variants keep known siblings', () {
    for (final raw in [
      'type="start">2',
      'type="stop">2',
      'type="unmeasured">0',
      'type="single">4',
    ]) {
      final s = _score(
        '<notations><ornaments><tremolo $raw</tremolo><turn/></ornaments>'
        '<articulations><tenuto/><breath-mark>tick</breath-mark><accent/></articulations></notations>',
      );
      expect(s.diagnostics.map((d) => d.feature), [
        'ornaments',
        'articulations',
      ]);
      expect(s.notation['n']!.marks.map((m) => m.kind), [
        NoteMarkKind.turn,
        NoteMarkKind.tenuto,
        NoteMarkKind.accent,
      ]);
    }
  });

  test('unsupported marks do not discard printable siblings', () {
    final score = _score('''<notations><ornaments><mordent long="yes"/>
    <trill-mark/><wavy-line type="start"/></ornaments>
    <fermata>curlew</fermata></notations>''');
    expect(score.notation['n']!.marks, [
      (kind: NoteMarkKind.trill, below: false),
    ]);
    expect(score.diagnostics.map((d) => d.feature), ['ornaments', 'fermata']);
  });
}
