import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

Score _score(String body) => readMusicXml('''
<score-partwise><part id="P"><measure>
<attributes><divisions>4</divisions></attributes>
$body
</measure></part></score-partwise>''');

const _root =
    '<root><root-step>B</root-step><root-alter>-1</root-alter></root>';
const _note =
    '<note><pitch><step>G</step><octave>3</octave></pitch><duration>8</duration></note>';

void main() {
  test('relative offsets and bass spellings preserve the music cursor', () {
    final score = _score('''
      <harmony>$_root<kind>dominant</kind>
        <bass><bass-step>F</bass-step><bass-alter>1</bass-alter></bass>
        <offset>6</offset></harmony>
      $_note
      <harmony>$_root<kind text="min">minor</kind><offset>-7</offset></harmony>
      <harmony>$_root<kind>major</kind><offset>-7</offset><staff>2</staff></harmony>
      <harmony print-object="no">$_root<kind>major</kind></harmony>
    ''');
    final bar = score.measures.single;
    expect(bar.harmonies.map((h) => (h.tick, h.text)), [
      (1, 'B♭min'),
      (1, 'B♭'),
      (6, 'B♭7/F♯'),
    ]);
    expect(bar.harmoniesFor({score.voices.single}).map((h) => h.text), [
      'B♭min',
      'B♭7/F♯',
    ]);
    expect(bar.harmoniesFor({(part: 'Q', staff: '1', voice: '1')}), isEmpty);
    expect(score.columns(0, 300).keys, [0, 1, 4, 6, 8]);
    expect(score.columnTicks(0), [0, 1, 4, 6, 8]);
    expect(score.columnTicks(0, includeHarmonies: false), [0, 4, 8]);
    expect(score.columnTicks(0, voices: {}), [0, 4, 8]);
    expect(score.columns(0, 240, minGap: 10).values, [0, 35, 120, 180, 240]);
    expect(score.columns(0, 300, includeHarmonies: false).keys, [0, 4, 8]);
    expect(bar.length, 8);
    expect(bar.notes.single.start, 0);
    expect(Timeline(score).soundingNotes.single.midi, 55);
    expect(score.diagnostics, isEmpty);
  });

  test('offset units follow divisions changes without introducing attacks', () {
    final score = _score('''
      <harmony>$_root<kind>minor-seventh</kind><offset>1</offset></harmony>
      $_note<attributes><divisions>8</divisions></attributes>
      <harmony>$_root<kind>major-seventh</kind><offset>1</offset></harmony>$_note
    ''');
    expect(score.ticksPerQuarter, 8);
    expect(score.measures.single.harmonies.map((h) => (h.tick, h.text)), [
      (2, 'B♭m7'),
      (17, 'B♭maj7'),
    ]);
    expect(Timeline(score).soundingNotes, hasLength(2));
  });

  test('unsupported analysis is diagnosed and out-of-bar offsets fail', () {
    final score = _score('''
      <harmony><function>V</function><kind>major</kind></harmony>
      <harmony>$_root<kind>major</kind><degree><degree-value>9</degree-value></degree></harmony>
      <harmony>$_root<kind>none</kind></harmony>$_note
    ''');
    expect(score.diagnostics.single.feature, 'harmony');
    expect(score.measures.single.harmonies.single.text, 'N.C.');
    for (final offset in ['-1', '8', '9', '0.5']) {
      expect(
        () => _score(
          '<harmony>$_root<kind>minor</kind><offset>$offset</offset></harmony>$_note',
        ),
        throwsFormatException,
      );
    }
  });
}
