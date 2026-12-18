import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

const n =
    '<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><lyric><text>a</text></lyric><lyric number="2"><text>b</text></lyric></note>';
const sign = '<sound segno="S"/>';
const ds = '<sound dalsegno="S"/>';
const dc = '<sound dacapo="yes"/>';
const fine = '<sound fine="yes"/>';
const to = '<sound tocoda="C"/>';
const coda = '<sound coda="C"/>';
const start =
    '<barline location="left"><repeat direction="forward"/></barline>';
String end(String again) =>
    '<barline><repeat direction="backward" after-jump="$again"/></barline>';
Score score(List<String> body) {
  final bars = body
      .map(
        (b) =>
            '<measure><attributes><divisions>1</divisions></attributes>$b</measure>',
      )
      .join();
  return readMusicXml(
    '<score-partwise><part id="P">$bars</part></score-partwise>',
  );
}

void main() {
  test('a formatting run is not a standalone navigation command', () {
    const label =
        '<words>D.C.</words><words font-style="italic"> study</words>';
    final doc = readMusicXmlDocument(
      '<score-partwise><part id="P"><measure>'
      '<attributes><divisions>1</divisions></attributes>'
      '<direction><direction-type>$label</direction-type></direction>$n'
      '<direction><direction-type><words>Fine</words></direction-type></direction>'
      '</measure></part></score-partwise>',
    );
    expect(doc.xml, contains(label));
    expect(doc.score.measures.single.words.map((w) => w.text), [
      'D.C. study',
      'Fine',
    ]);
    expect(Timeline(doc.score).visits, hasLength(1));
  });

  test('a repeat cannot compete with Fine or To Coda on return', () {
    for (final stop in [fine, to]) {
      expect(
        () => score([
          '$start$n',
          '$n$stop${end("yes")}',
          '$n$dc',
          if (stop == to) '$coda$n',
        ]),
        throwsUnsupportedError,
      );
      final s = score([
        '$start$n',
        '$n$stop${end("no")}',
        '$n$dc',
        if (stop == to) '$coda$n',
      ]);
      expect(Timeline(s).visits.map((v) => v.measure), [
        0,
        1,
        0,
        1,
        2,
        0,
        1,
        if (stop == to) 3,
      ]);
    }
  });

  test('only backward repeats can specify after-jump', () {
    final invalid = start.replaceFirst(
      'direction=',
      'after-jump="yes" direction=',
    );
    expect(
      () => score(['$invalid$n', '$n${end("no")}']),
      throwsUnsupportedError,
    );
  });

  test('parts must agree on repeat policy and named targets', () {
    String part(String id, String target, String again) =>
        '<part id="$id"><measure><attributes><divisions>1</divisions></attributes>'
        '$start<sound segno="$target"/>$n${end(again)}</measure>'
        '<measure>$n$fine</measure><measure>$n$ds</measure></part>';
    Score pair(String target, String again) => readMusicXml(
      '<score-partwise>${part("P", "S", "yes")}${part("Q", target, again)}</score-partwise>',
    );
    expect(() => pair('T', 'yes'), throwsUnsupportedError);
    expect(() => pair('S', 'no'), throwsUnsupportedError);
    expect(Timeline(pair('S', 'yes')).visits.map((v) => v.measure), [
      0,
      0,
      1,
      2,
      0,
      0,
      1,
    ]);
  });

  test('the visit budget also applies across a return with repeats', () {
    final s = Score(
      1,
      1,
      List.filled(4000, Measure(1, 120, [], repeatAfterJump: true)),
      repeats: const [
        (
          start: 0,
          end: 3998,
          times: 16,
          firstEnding: null,
          secondEndingEnd: null,
        ),
      ],
      jumpRoute: (segno: null, jump: 3999, until: 3998, coda: null),
    );
    expect(() => Timeline(s), throwsUnsupportedError);
  });

  test('two multi-bar endings preserve the original visit order', () {
    final s = score([
      n,
      n,
      n,
      n,
      n,
      n,
      '<barline location="left"><ending number="1" type="start"/></barline>$n',
      '$n<barline><ending number="1" type="stop"/><repeat direction="backward"/></barline>',
      '<barline location="left"><ending number="2" type="start"/></barline>$n',
      '$n<barline><ending number="2" type="discontinue"/></barline>',
    ]);
    expect(Timeline(s).visits.map((v) => v.measure + 1), [
      1,
      2,
      3,
      4,
      5,
      6,
      7,
      8,
      1,
      2,
      3,
      4,
      5,
      6,
      9,
      10,
    ]);
    expect(s.measures.last.endingDiscontinued, isTrue);
  });
  test('named D.S. returns once to Segno and stops exactly at Fine', () {
    final s = score([n, '$sign$n', '$n$fine', '$n$ds']);
    final t = Timeline(s);
    expect(t.visits.map((v) => v.measure), [0, 1, 2, 3, 1, 2]);
    expect(t.duration, const Duration(seconds: 3));
    expect(t.events.map((e) => e.lyric).join(), 'aaaabb');
    expect(t.visitAt(t.duration), isNull);
    expect(
      Timeline(
        s,
        plan: PerformancePlan([const PerformanceSection(0, 4)]),
      ).visits,
      hasLength(4),
    );
  });
  test('D.S. and D.C. al Coda play the tail once', () {
    for (final dal in [true, false]) {
      final t = Timeline(
        score([
          n,
          '${dal ? sign : ""}$n',
          '$n$to',
          '$n${dal ? ds : dc}',
          '$coda$n',
          n,
        ]),
      );
      expect(t.visits.map((v) => v.measure), [
        0,
        1,
        2,
        3,
        if (!dal) 0,
        1,
        2,
        4,
        5,
      ]);
      expect(t.events.last.lyric, 'a');
    }
  });
  test('D.C. al Fine with an explicit repeat policy', () {
    for (final again in ['yes', 'no']) {
      final t = Timeline(
        score(['$start$n', '$n${end(again)}', '$n$fine', '$n$dc']),
      );
      expect(t.visits.map((v) => v.measure), [
        0,
        1,
        0,
        1,
        2,
        3,
        0,
        1,
        if (again == 'yes') ...[0, 1],
        2,
      ]);
    }
  });
  test('ambiguous, nested or mid-bar routes fail before playback', () {
    for (final bars in [
      ['$sign$n', '$n$fine', '$n<sound dalsegno="T"/>'],
      ['$sign$n', '$n$to', '$n$ds', '<sound coda="D"/>$n'],
      [n, '$n$to', '$n$dc'],
      ['$start$n', '$sign$n${end("yes")}', '$n$fine', '$n$ds'],
      ['$sign$start$n', '$n$to', '$n${end("no")}', '$n$ds', '$coda$n'],
      [
        '$start$n',
        '<barline location="left"><ending number="1" type="start"/></barline>$n'
            '<barline><ending number="1" type="stop"/><repeat direction="backward" after-jump="yes"/></barline>',
        '<barline location="left"><ending number="2" type="start"/></barline>$n'
            '<barline><ending number="2" type="stop"/></barline>',
        '$n$fine',
        '$n$dc',
      ],
      ['$sign$n', '$n$fine', '$n$ds', '$n$ds'],
      ['$n$sign', '$n$fine', '$n$ds'],
      ['$sign$n', '$n$fine$n', '$n$ds'],
      ['$start$n', '$start$n', '$n${end("yes")}', '$n${end("no")}'],
      [
        '$start$n',
        '$n<barline><repeat direction="backward"/></barline>',
        '$n$fine',
        '$n$dc',
      ],
      ['$sign$n', '$n$to', '$n$ds', '$n$coda'],
    ]) {
      expect(
        () => score(bars),
        throwsUnsupportedError,
        reason: bars.toString(),
      );
    }
  });
}
