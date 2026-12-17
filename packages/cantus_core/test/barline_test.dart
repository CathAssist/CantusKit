import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

const _note = '<note><rest/><duration>1</duration></note>';
const _double =
    '<barline location="right"><bar-style>light-light</bar-style></barline>';

String _part(String id, String end, {String start = '', String voices = ''}) =>
    '''<part id="$id">
  <measure><attributes><divisions>1</divisions></attributes>
  $_note$voices$end</measure>
  <measure>$start$_note<barline><bar-style>light-heavy</bar-style></barline></measure>
  </part>''';

Score _read(String parts) =>
    readMusicXml('<score-partwise>$parts</score-partwise>');

void main() {
  test('right, default and adjacent left marks share one written boundary', () {
    const left =
        '<barline location="left"><bar-style>light-light</bar-style></barline>';
    final score = _read(
      _part(
            'A',
            _double,
            voices: '''<backup><duration>1</duration></backup>
      <note><rest/><duration>1</duration><voice>2</voice></note>''',
          ) +
          _part('B', '') +
          _part('C', '', start: left),
    );
    expect(score.voices, hasLength(4));
    expect(score.measures.map((m) => m.rightBarline), [
      BarlineStyle.lightLight,
      BarlineStyle.lightHeavy,
    ]);
    expect(
      _read(_part('A', '', start: left)).measures.first.rightBarline,
      BarlineStyle.lightLight,
    );
    expect(score.diagnostics, isEmpty);
    expect(score.repeats, isEmpty);
    expect(Timeline(score).visits.map((v) => v.measure), [0, 1]);
  });

  test(
    'conflicts and unsupported placement leave the first style and clock intact',
    () {
      final score = _read(
        _part('A', '<barline><bar-style>regular</bar-style></barline>') +
            _part(
              'B',
              _double,
              start:
                  '<barline location="middle"><bar-style>light-light</bar-style></barline>',
            ),
      );
      expect(score.measures.first.rightBarline, BarlineStyle.regular);
      expect(
        score.diagnostics,
        containsAll([
          (feature: 'conflicting-bar-style', part: 'B', measure: 0),
          (feature: 'bar-style', part: 'B', measure: 1),
        ]),
      );
      expect(
        Timeline(score).duration,
        Timeline(_read(_part('A', ''))).duration,
      );
    },
  );

  test('repeat strokes still follow the repeat navigation', () {
    final score = _read(
      _part(
        'A',
        '''<barline location="right">
      <bar-style>light-heavy</bar-style><repeat direction="backward"/></barline>''',
      ),
    );
    expect(score.diagnostics, isEmpty);
    expect(Timeline(score).visits.map((v) => v.measure), [0, 0, 1]);
  });
}
