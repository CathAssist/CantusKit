import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

Score _score(String marks) => readMusicXml('''<score-partwise>
<part id="P"><measure><attributes><divisions>1</divisions></attributes>
<note id="n"><rest/><duration>2</duration>$marks</note>
</measure></part></score-partwise>''');

void main() {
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
