import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

void main() {
  final xml = File('example/choir.musicxml').readAsStringSync();
  final score = readMusicXml(xml);
  final timeline = Timeline(score);
  List<Occurrence> at(int ms) => timeline.activeAt(Duration(milliseconds: ms));
  Occurrence melody(int ms) => at(
    ms,
  ).singleWhere((e) => e.note.voice.part == 'SA' && e.note.voice.voice == '1');

  test('two voices per part share a cursor with backup', () {
    expect(score.measures.map((bar) => bar.length), [8, 8]);
    expect(
      at(320).map((e) => e.note.id),
      unorderedEquals(['S0_1', 'A0_0', 'T0_0', 'B0_0']),
    );
    expect(at(320).singleWhere((e) => e.note.id == 'B0_0').note.pitch, isNull);
    expect(timeline.events, hasLength(52));
  });
  test('forward makes a gap without inserting a sounding note', () {
    expect(at(2100), hasLength(3));
    expect(at(2750), hasLength(4));
  });
  test('a melisma moves the note cursor but retains the lyric source', () {
    expect(melody(249).note.id, 'S0_0');
    expect(melody(250).note.id, 'S0_1');
    expect(melody(250).lyricSourceId, 'S0_0');
    expect(melody(499).lyric, '晨');
    expect(melody(500).lyric, '光');
  });
  test('tempo changes affect both passes and support backward seeks', () {
    expect(melody(2750).lyric, '地');
    expect(melody(2749).lyric, '大');
    expect(melody(5320).lyric, '晚');
    expect(melody(320).lyric, '晨');
    expect(melody(7750).lyric, '谷');
    expect(melody(5320).note.id, melody(320).note.id);
  });
  test('whole-score loop uses half-open intervals', () {
    expect(melody(4999).pass, 1);
    expect(melody(5000).pass, 2);
    expect(timeline.duration, const Duration(seconds: 10));
    expect(at(-1), isEmpty);
    expect(at(10000), isEmpty);
  });
  test('time-only filters a lyric even when its number matches', () {
    final changed = readMusicXml(
      xml.replaceFirst('time-only="1"', 'time-only="2"'),
    );
    expect(
      Timeline(changed).activeAt(Duration.zero).every((e) => e.lyric.isEmpty),
      isTrue,
    );
  });
  test('anchors include empty quarter positions for continuation dashes', () {
    expect(score.columns(1, 400).keys, [0, 1, 2, 4, 6, 8]);
    expect(score.columns(0, 400)[8], 400);
    expect(() => score.columns(0, 10), throwsArgumentError);
  });
  test(
    'chords preserve duration, pitch spelling and fixed verse selection',
    () {
      final morning = readMusicXml(
        File('example/morning.musicxml').readAsStringSync(),
      );
      final second = Timeline(morning, verse: '2');
      expect(second.events, hasLength(77));
      expect(second.activeAt(Duration.zero), hasLength(7));
      expect(
        second
            .activeAt(Duration.zero)
            .singleWhere((e) => e.lyric.isNotEmpty)
            .lyric,
        '晚',
      );
      expect(second.events.any((e) => e.note.pitch?.alter == -1), isTrue);
      expect(second.duration.inMicroseconds, (16 * 60000000 / 88).round());
    },
  );
  test('missing note IDs, inherited tempo and changing divisions', () {
    final s = readMusicXml(
      '<score-partwise><part id="P1">'
      '<measure><attributes><divisions>3</divisions></attributes><sound tempo="60"/>'
      '<note><rest/><duration>3</duration></note></measure>'
      '<measure><attributes><divisions>2</divisions></attributes>'
      '<note><rest/><duration>2</duration></note></measure>'
      '</part></score-partwise>',
    );
    expect(s.ticksPerQuarter, 6);
    expect(Timeline(s).duration, const Duration(seconds: 2));
    expect(Timeline(s).events.map((e) => e.note.id).toSet(), hasLength(2));
  });
  test('rejects invalid cursor movements and unsupported endings', () {
    expect(
      () => readMusicXml(
        xml.replaceFirst(
          '<backup>\n        <duration>8',
          '<backup>\n        <duration>9',
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => readMusicXml(
        xml.replaceFirst('<repeat', '<ending number="1" type="start"/><repeat'),
      ),
      throwsUnsupportedError,
    );
  });
}
