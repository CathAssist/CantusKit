import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

const _note =
    '<note><pitch><step>D</step><octave>4</octave></pitch>'
    '<duration>2</duration></note>';
const _free = '<attributes><time><senza-misura/></time></attributes>';
const _meter =
    '<attributes><time><beats>2</beats><beat-type>4</beat-type></time></attributes>';
const _fine = '<sound fine="yes"/>';
const _dc = '<sound dacapo="yes"/>';

Score _read(List<String> bars) => readMusicXml(
  '<score-partwise><part id="P">'
  '${bars.map((b) => '<measure><attributes><divisions>1</divisions></attributes>$b</measure>').join()}'
  '</part></score-partwise>',
);

void main() {
  final xml = File(
    '../../testdata/support/free_time.musicxml',
  ).readAsStringSync();
  final score = readMusicXmlDocument(xml).score;

  test('free time inherits until a new meter and keeps tempo changes', () {
    final s = _read([
      _note,
      '$_free<sound tempo="60"><offset>1</offset></sound>$_note',
      _note,
      '$_meter$_note',
    ]);
    expect(s.measures.map((m) => m.freeTime), [false, true, true, false]);
    expect(s.measures[2].staffFor(s.voices.first).time, isNull);
    expect(s.measures.last.staffFor(s.voices.first).time!.beats, 2);
    expect(s.columns(0, 200).keys, [0, 1, 2]);
    expect(s.columns(1, 200).keys, [0, 2]);
    final t = Timeline(s);
    expect(t.beats.map((b) => b.start.inMilliseconds), [0, 500, 4500, 5500]);
    expect(t.visits.map((v) => v.end.inMilliseconds), [1000, 2500, 4500, 6500]);
    expect(
      t.writtenPositionAt(const Duration(milliseconds: 2000))!.tick,
      closeTo(1.5, .001),
    );
  });

  test('one printed refrain, four whole phrases and a final Fine', () {
    expect(score.daCapoFine, 0);
    expect(score.daCapoVerses, ['1', '2', '3', '4']);
    expect(score.measures, hasLength(3));
    expect(score.measures[1].notes.first.length, 8 * score.ticksPerQuarter);
    final control = CantusController(score);
    final t = control.timeline;
    expect(t.visits.map((v) => v.measure), [
      0,
      1,
      2,
      0,
      1,
      2,
      0,
      1,
      2,
      0,
      1,
      2,
      0,
    ]);
    expect(t.duration, const Duration(milliseconds: 20500));
    expect(t.beats.map((b) => b.start.inSeconds), [0, 5, 10, 15, 20]);
    final answers = t.eventsInMeasure(0).where((e) => e.note.id == 'answer');
    expect(answers.map((e) => e.pass), [1, 2, 3, 4, 5]);
    expect(answers.every((e) => e.lyric == '听'), isTrue);
    const words = ['晨风吹过山谷', '白云飘向远方', '晚霞映在湖畔', '星光落满长街'];
    for (final (i, text) in words.indexed) {
      for (final offset in [500, 4499]) {
        final now = control.at(Duration(milliseconds: i * 5000 + offset));
        final e = now.lyrics.single;
        expect(e.lyric, text);
        expect(e.lyricSourceId, 'phrase');
        expect(t.lyricLineOf(e), '${i + 1}');
        expect(e.end - e.start, const Duration(seconds: 4));
      }
    }
  });

  test('fixed verses keep the response and explicit sections replace D.C.', () {
    final selected = Timeline(score, verse: '3');
    expect(selected.visits.map((v) => v.measure), [0, 1, 2, 0]);
    expect(selected.events.map((e) => e.lyric).join(), '听晚霞映在湖畔霞听');
    final custom = Timeline(
      score,
      verse: '4',
      plan: PerformancePlan(const [
        PerformanceSection(1, 2, verse: '2'),
        PerformanceSection(1, 2),
      ]),
    );
    expect(custom.events.map((e) => e.lyric).join(), '白云飘向远方星光落满长街');
    expect(custom.beats, isEmpty);
  });

  test('ordinary D.C. returns once, respecting offsets and time-only', () {
    final second = _note.replaceFirst('<note>', '<note time-only="2">');
    final s = _read([
      '$second<direction><direction-type><words>Fine</words></direction-type>'
          '<offset>-1</offset>$_fine</direction>',
      '$_note<sound dacapo="yes"><offset>2</offset></sound>$_note',
    ]);
    final t = Timeline(s);
    expect(t.visits.map((v) => v.measure), [0, 1, 0]);
    expect(t.eventsInMeasure(0).single.pass, 2);
    expect(t.beats, hasLength(8));
    final metered = readMusicXml(
      xml.replaceAll(
        '<senza-misura/>',
        '<beats>4</beats><beat-type>4</beat-type>',
      ),
    );
    expect(metered.daCapoVerses, isEmpty);
    expect(Timeline(metered).visits.map((v) => v.measure), [0, 1, 2, 0]);
  });

  test('standalone printed directions work, unrelated words stay inert', () {
    String words(String text) =>
        '<direction><direction-type><words>$text</words></direction-type></direction>';
    final s = _read([
      '$_note${words('FINE.')}',
      '$_note${words('D.C. al Fine')}',
    ]);
    expect(Timeline(s).visits.map((v) => v.measure), [0, 1, 0]);
    expect(_read(['$_note${words("a fine day")}']).daCapoFine, isNull);
  });

  test('conflicting printed rows do not create extra D.C. passes', () {
    final inconsistent = readMusicXml(
      xml.replaceFirst(
        '<lyric number="4"><text>星</text>',
        '<lyric number="5"><text>星</text>',
      ),
    );
    expect(inconsistent.daCapoVerses, isEmpty);
    expect(Timeline(inconsistent).visits.map((v) => v.measure), [0, 1, 2, 0]);
  });

  test('ambiguous, unbounded or partial jumps fail explicitly', () {
    for (final bars in [
      ['$_note$_fine', '$_note$_dc', _note],
      ['$_note$_fine', '$_note$_fine', '$_note$_dc'],
      ['$_note$_fine$_note', '$_note$_dc'],
      ['$_note$_fine', '$_note$_dc$_note'],
      [
        '$_note$_fine',
        '$_note$_dc<barline><repeat direction="backward"/></barline>',
      ],
      ['$_note$_fine', '$_note<sound dalsegno="S"/>'],
      ['$_note<sound fine="2"/>', '$_note$_dc'],
      ['$_note$_free'],
      [
        '<attributes><time><senza-misura/><beats>4</beats></time></attributes>$_note',
      ],
    ]) {
      expect(
        () => _read(bars),
        throwsUnsupportedError,
        reason: bars.toString(),
      );
    }
    final tooMany = xml.replaceFirst(
      '</lyric>\n        <lyric number="1">',
      '</lyric>'
          '${List.generate(13, (i) => '<lyric number="${i + 5}"><text>x</text></lyric>').join()}'
          '<lyric number="1">',
    );
    expect(() => Timeline(readMusicXml(tooMany)), throwsUnsupportedError);
  });
}
