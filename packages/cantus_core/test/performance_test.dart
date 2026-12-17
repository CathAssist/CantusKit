import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

const note =
    '<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration></note>';
const start =
    '<barline location="left"><repeat direction="forward"/></barline>';
const end =
    '<barline location="right"><repeat direction="backward"/></barline>';

String _word(String lyrics) => note.replaceFirst('</note>', '$lyrics</note>');

Score scoreOf(List<String> measures) {
  final xml = [
    for (final (i, body) in measures.indexed)
      '<measure number="$i"><attributes><divisions>1</divisions></attributes>$body</measure>',
  ].join();
  return readMusicXml(
    '<score-partwise><part id="P">$xml</part></score-partwise>',
  );
}

void main() {
  final choir = readMusicXml(File('example/choir.musicxml').readAsStringSync());
  final morning = readMusicXml(
    File('example/morning.musicxml').readAsStringSync(),
  );

  test('measure lookup follows the itinerary, filtering and source order', () {
    final score = scoreOf([
      note,
      note.replaceFirst('<note>', '<note time-only="2">'),
      note,
      '<forward><duration>1</duration></forward>',
    ]);
    final timeline = Timeline(
      score,
      plan: PerformancePlan([
        const PerformanceSection(1, 4),
        const PerformanceSection(2, 3),
        const PerformanceSection(1, 3),
      ]),
    );
    expect(timeline.eventsInMeasure(0), isEmpty);
    expect(timeline.eventsInMeasure(1).single.pass, 2);
    expect(timeline.eventsInMeasure(2).map((e) => e.pass), [1, 2, 3]);
    expect(timeline.eventsInMeasure(3), isEmpty);
    final song = Timeline(
      morning,
      plan: PerformancePlan.verses(morning, ['2', '1']),
    );
    for (var i = 0; i < morning.measures.length; i++) {
      expect(
        song.eventsInMeasure(i),
        orderedEquals(song.events.where((e) => e.measure == i)),
      );
    }
  });

  test('display, follow, solo, mute and volume are independent', () {
    final c = CantusController(morning);
    final lead = morning.voices.first, organ = morning.voices.last;
    final bass = morning.voices.singleWhere((v) => v.part == 'PB');
    final timeline = c.timeline;
    for (final voice in morning.voices) {
      c.setVisible(voice, voice == bass);
    }
    c.followVoice = lead;
    c.setMuted(lead, true);
    c.setSolo(organ, true);
    c.setVolume(organ, 0.4);
    final now = c.at(Duration.zero);
    expect(now.visible.single.note.voice, bass);
    expect(now.audible, hasLength(3));
    expect(now.audible.every((e) => e.note.voice == organ), isTrue);
    expect(now.lyrics.single.lyric, '晨');
    expect(c.visibleVoices, {bass});
    expect(c.audibleVoices, {organ});
    c.setSolo(bass, true);
    expect(c.audibleVoices, {bass, organ});
    c.setMuted(organ, true);
    expect(c.gain(organ), 0);
    expect(c.volume(organ), 0.4);
    c.setMuted(organ, false);
    expect(c.gain(organ), 0.4);
    c.setVolume(organ, 0);
    expect(c.audibleVoices, {bass});
    c.followVoice = bass;
    expect(c.at(Duration.zero).lyrics, isEmpty);
    c.followVoice = null;
    expect(c.at(Duration.zero).lyrics.single.lyric, '晨');
    expect(c.timeline, same(timeline));
    expect(() => c.setVolume(organ, double.nan), throwsArgumentError);
    expect(() => c.setVolume(organ, 1.1), throwsArgumentError);
    expect(() => c.setVisible(choir.voices.first, false), throwsArgumentError);
    expect(() => c.followVoice = choir.voices.first, throwsArgumentError);
  });

  test(
    'two voices on one staff can be selected separately and rests never sound',
    () {
      final c = CantusController(choir);
      final lead = choir.voices.first;
      final b = c.at(const Duration(milliseconds: 320));
      expect(b.visible, hasLength(4));
      expect(b.audible, hasLength(3));
      c.setVisible(lead, false);
      expect(
        choir.columns(0, 320, voices: c.visibleVoices).containsKey(1),
        isFalse,
      );
      c.setSolo(lead, true);
      expect(c.at(Duration.zero).audible.single.note.id, 'S0_0');
      expect(c.at(const Duration(milliseconds: 5320)).lyrics.single.lyric, '晚');
    },
  );

  test('verses 1, 3 and 5 with a fixed refrain, intro and outro', () {
    final score = scoreOf([
      note,
      """
      <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration>
        <lyric number="1"><text>A</text></lyric>
        <lyric number="3" time-only="2"><text>B</text></lyric>
        <lyric number="5"><text>C</text></lyric></note>""",
      """<note><pitch><step>F</step><octave>4</octave></pitch><duration>1</duration>
        <lyric number="R"><text>R</text></lyric></note>""",
      note,
    ]);
    final plan = PerformancePlan([
      const PerformanceSection(0, 1),
      for (final line in ['1', '3', '5']) ...[
        PerformanceSection(1, 2, verse: line),
        const PerformanceSection(2, 3, verse: 'R'),
      ],
      const PerformanceSection(3, 4),
    ]);
    final t = Timeline(score, plan: plan);
    expect(t.events.map((e) => e.lyric), [
      '',
      'A',
      'R',
      'B',
      'R',
      'C',
      'R',
      '',
    ]);
    expect(t.visits.map((e) => e.pass), [1, 1, 1, 2, 2, 3, 3, 1]);
    expect(t.visits[3].verse, '3');
    expect(t.lyricLineOf(t.events[3]), '3');
    expect(t.lyricLineOf(t.events[4]), 'R');
    expect(t.events[1].note.id, t.events[5].note.id);
    expect(t.duration, const Duration(seconds: 4));
    for (final (i, visit) in t.visits.indexed) {
      expect(t.visitIndexAt(visit.start), i);
      expect(t.visitIndexAt(visit.end - const Duration(microseconds: 1)), i);
    }
    expect(t.visitIndexAt(const Duration(microseconds: -1)), isNull);
    expect(t.visitIndexAt(t.duration), isNull);
    expect(t.visitAt(const Duration(seconds: 2)), t.visits[4]);
    expect(t.visitAt(Duration.zero), t.visits.first);
    expect(t.visitAt(t.duration), isNull);
    expect(t.visitAt(const Duration(microseconds: -1)), isNull);
  });

  test(
    'explicit routes replace written repeats and time-only still filters',
    () {
      final t = Timeline(choir, plan: PerformancePlan.verses(choir, ['2']));
      expect(t.duration, const Duration(seconds: 5));
      expect(t.activeAt(Duration.zero).every((e) => e.lyric.isEmpty), isTrue);
      final song = Timeline(
        morning,
        plan: PerformancePlan.verses(morning, ['2', '1']),
      );
      expect(song.events.where((e) => e.note.id == 'S0').map((e) => e.lyric), [
        '晚',
        '晨',
      ]);
    },
  );

  test(
    'local repeats and note time-only leave the performed measure length intact',
    () {
      final s = scoreOf([
        note,
        '$start${note.replaceFirst('<note>', '<note time-only="2">')}',
        '$note$end',
        note,
      ]);
      final t = Timeline(s);
      expect(s.passes, 1);
      expect(t.visits.map((v) => v.measure), [0, 1, 2, 1, 2, 3]);
      expect(t.visits.map((v) => v.pass), [1, 1, 1, 2, 2, 1]);
      expect(t.activeAt(const Duration(milliseconds: 500)), isEmpty);
      expect(t.visitIndexAt(const Duration(milliseconds: 750)), 1);
      expect(t.visitAt(const Duration(milliseconds: 500))!.measure, 1);
      expect(t.activeAt(const Duration(milliseconds: 1500)).single.pass, 2);
      expect(t.duration, const Duration(seconds: 3));
    },
  );

  test('paired endings visit the shared passage twice, then resume once', () {
    final score = scoreOf([
      '$start$note',
      '<barline location="left"><ending number="1" type="start"/></barline><sound tempo="60"/>$note'
          '<barline location="right"><ending number="1" type="stop"/><repeat direction="backward"/></barline>',
      '<barline location="left"><ending number="2" type="start"/></barline>$note'
          '<barline location="right"><ending number="2" type="discontinue"/></barline>',
      note,
    ]);
    final t = Timeline(score);
    expect(t.visits.map((v) => v.measure), [0, 1, 0, 2, 3]);
    expect(t.visits.map((v) => v.pass), [1, 1, 2, 2, 1]);
    expect(t.visits.map((v) => v.start.inMilliseconds), [
      0,
      500,
      1500,
      2000,
      2500,
    ]);
    expect(t.duration, const Duration(milliseconds: 3000));
  });

  test('chains of ties respect time-only and retain unmatched attacks', () {
    final first = note.replaceFirst(
      '</note>',
      '<tie type="start" time-only="1"/><lyric><text>A</text></lyric></note>',
    );
    final middle = note.replaceFirst(
      '</note>',
      '<tie type="stop"/><tie type="start"/></note>',
    );
    final last = note.replaceFirst('</note>', '<tie type="stop"/></note>');
    final t = Timeline(scoreOf(['$start$first', middle, '$last$end']));
    expect(t.events.map((e) => e.lyric), ['A', 'A', 'A', 'A', '', '']);
    expect(t.soundingNotes.map((n) => n.attack.start.inMilliseconds), [
      0,
      1500,
      2000,
    ]);
    expect(t.soundingNotes.map((n) => n.end.inMilliseconds), [
      1500,
      2000,
      3000,
    ]);
    expect(t.soundingNotes.last.attack, t.events[4]);
    final gap = Timeline(
      scoreOf([first, '<forward><duration>1</duration></forward>', last]),
    );
    expect(gap.soundingNotes, hasLength(2));
    expect(gap.events.last.lyric, isEmpty);
  });

  test('melisma crosses a bar line but never leaks across a jump', () {
    final s = scoreOf([
      note.replaceFirst(
        '</note>',
        '<lyric><text>晨</text><extend type="start"/></lyric></note>',
      ),
      note,
      note.replaceFirst(
        '</note>',
        '<lyric><extend type="stop"/></lyric></note>',
      ),
    ]);
    final t = Timeline(s);
    expect(t.events.map((e) => e.lyric), ['晨', '晨', '晨']);
    expect(t.events.last.lyricSourceId, t.events.first.note.id);
    final skip = Timeline(
      s,
      plan: PerformancePlan(const [
        PerformanceSection(0, 1),
        PerformanceSection(2, 3),
      ]),
    );
    expect(skip.events.last.lyric, isEmpty);
  });

  test('a reused line retains its identity on unmarked notes and chords', () {
    const pitch = '<pitch><step>D</step><octave>4</octave></pitch>';
    final s = scoreOf([
      '$start<note id="a">$pitch<duration>1</duration><voice>alto</voice>'
          '<staff>2</staff><lyric number="R"><text>欢</text><extend/></lyric></note>'
          '<note><chord/>$pitch<duration>1</duration></note>'
          '<note>$pitch<duration>1</duration><voice>alto</voice><staff>2</staff></note>$end',
    ]);
    expect(s.voices.single, (part: 'P', staff: '2', voice: 'alto'));
    final t = Timeline(s);
    expect(t.events.map((e) => e.lyric), ['欢', '', '欢', '欢', '', '欢']);
    expect(t.lyricLineOf(t.events.last), 'R');
    expect(t.events.last.lyricSourceId, 'a');
    expect(t.events.last.pass, 2);
  });

  test('shared endings respect sparse lyrics, time-only and extensions', () {
    final both = _word(
      '<lyric number="A"><text>a</text></lyric>'
      '<lyric number="B"><text>b</text></lyric>',
    );
    final first = _word('<lyric number="A"><text>a</text></lyric>');
    final limited = _word(
      '<lyric number="A" time-only="2"><text>c</text></lyric>',
    );
    final shared = _word(
      '<lyric number="A"><text>d</text><extend type="start"/></lyric>',
    );
    final stop = _word('<lyric number="A"><extend type="stop"/></lyric>');
    final score = scoreOf(['$both$first$both', '$limited$shared$note$stop']);
    final t = Timeline(score, plan: PerformancePlan.verses(score, ['B', 'B']));
    expect(t.events.map((e) => e.lyric), [
      'b',
      '',
      'b',
      '',
      'd',
      'd',
      'd',
      'b',
      '',
      'b',
      'c',
      'd',
      'd',
      'd',
    ]);
    expect(t.lyricLineOf(t.events.last), 'A');
    expect(t.events.last.lyricSourceId, t.events[11].note.id);
    expect(Timeline(scoreOf([first]), verse: 'B').events.single.lyric, isEmpty);
  });

  test('a later verse entry keeps sparse lyrics out of the shared ending', () {
    const a = '<lyric number="1"><text>A</text></lyric>';
    const b = '<lyric number="2"><text>B</text></lyric>';
    final s = scoreOf([_word(a + b), _word(a), _word(b), _word(a)]);
    final second = Timeline(s, verse: '2');
    expect(second.events.map((e) => e.lyric), ['B', '', 'B', 'A']);
    expect(second.lyricLineOf(second.events.last), '1');
  });

  test('a single-line gap does not interrupt an explicit verse extension', () {
    const a = '<lyric number="1"><text>A</text></lyric>';
    final s = scoreOf([
      _word('$a<lyric number="2"><text>B</text><extend type="start"/></lyric>'),
      _word(a),
      _word('<lyric number="2"><extend type="stop"/></lyric>'),
      _word(a),
    ]);
    final t = Timeline(s, verse: '2');
    expect(t.events.map((e) => e.lyric), ['B', 'B', 'B', 'A']);
    expect(t.events[2].lyricSourceId, t.events.first.note.id);
  });

  test('shared lyrics use printed row order across reordered lyric tags', () {
    const a = '<lyric number="1"><text>A</text></lyric>';
    const b = '<lyric number="2"><text>B</text></lyric>';
    final s = scoreOf([_word(a + b), _word(b + a), _word(a)]);
    expect(s.lyricLines.values.single, orderedEquals(['1', '2']));
    final t = Timeline(s, verse: '2');
    expect(t.events.map((e) => e.lyric), ['B', 'B', 'A']);
    expect(t.lyricLineOf(t.events.last), '1');
  });

  test('invalid plans, unsupported navigation and unbounded repeats fail', () {
    expect(() => PerformancePlan([]), throwsArgumentError);
    expect(
      () => PerformancePlan(const [PerformanceSection(1, 1)]),
      throwsArgumentError,
    );
    expect(
      () => Timeline(
        choir,
        plan: PerformancePlan(const [PerformanceSection(0, 3)]),
      ),
      throwsRangeError,
    );
    expect(
      () => scoreOf(['$start$note', '$start$note$end']),
      throwsUnsupportedError,
    );
    expect(
      () => scoreOf([
        '$note${end.replaceFirst('backward"', 'backward" times="17"')}',
      ]),
      throwsFormatException,
    );
    expect(
      () => scoreOf(['$note<sound dacapo="yes"/>']),
      throwsUnsupportedError,
    );
  });
}
