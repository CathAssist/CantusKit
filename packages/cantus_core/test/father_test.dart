import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:test/test.dart';

const _verse1 = '父亲啊父亲我全心交付你使我成为你的所喜无论你如何我都感谢你我已准备好我愿接受';
const _verse2 = '父亲啊父亲我全心信赖你将我灵放在你手里我给你这颗充满爱的心我唯一希望只属于你';
const _ending = '你是我的父亲，我全心交付你，你是我的父亲，我全心信赖你。';

void main() {
  final score = readMusicXml(
    File('../../testdata/father/父亲啊父亲.musicxml').readAsStringSync(),
  );
  final voice = score.voices.single;
  final bars = score.measures;

  test('pickup, duplicate lyric lines and harmony offsets survive import', () {
    expect(score.title, '父亲啊父亲');
    expect(score.ticksPerQuarter, 480);
    expect(bars, hasLength(25));
    expect(bars.first.implicit, isTrue);
    expect(bars.first.length, 240);
    expect(bars.skip(1).map((m) => m.length), everyElement(960));
    expect(bars.first.tempo, 80);
    expect(score.lyricLines[voice], {'1', '2'});
    expect(
      bars.expand((m) => m.notes).where((n) => n.lyrics.length == 2),
      hasLength(38),
    );
    final marks = bars.expand((m) => m.harmonies);
    expect(marks, hasLength(26));
    expect(marks.where((h) => h.tick == 480), hasLength(5));
    expect(bars[16].harmonies.map((h) => (h.tick, h.text)), [
      (0, 'D'),
      (480, 'Em'),
    ]);
    expect(score.diagnostics.map((d) => d.feature).toSet(), {
      'duplicate-lyric-number',
    });
    expect(Timeline(score).duration, const Duration(milliseconds: 36375));
  });

  test('the second verse joins the first printed line mid-measure', () {
    final t = Timeline(score, plan: PerformancePlan.verses(score, ['1', '2']));
    expect(t.duration, const Duration(milliseconds: 72750));
    expect(t.soundingNotes, hasLength(124));
    // The opening half beat is before the first downbeat on both passes.
    expect(t.beats, hasLength(96));
    expect(t.beats.first.start, const Duration(milliseconds: 375));
    expect(t.beats.elementAt(48).start, const Duration(milliseconds: 36750));
    for (final pass in [1, 2]) {
      final notes = t.events
          .where((e) => e.pass == pass && e.note.pitch != null)
          .toList();
      expect(
        notes.map((e) => e.lyric).join(),
        (pass == 1 ? _verse1 : _verse2) + _ending,
      );
      for (final (index, e) in notes.indexed) {
        expect(e.lyricSourceId, e.note.id);
        expect(t.lyricLineOf(e), index < 38 ? '$pass' : '1');
      }
    }
    final before = t.activeAt(const Duration(microseconds: 59999999)).single;
    final after = t.activeAt(const Duration(seconds: 60)).single;
    expect(
      (before.measure, t.lyricLineOf(before), before.lyric),
      (16, '2', '你'),
    );
    expect((after.measure, t.lyricLineOf(after), after.lyric), (16, '1', '你'));
    expect(before.lyricSourceId, isNot(after.lyricSourceId));
    expect(t.visitAt(after.start)!.verse, '2');
  });

  test('fixed, reordered and partial plans agree on the ending', () {
    final second = CantusController(score, verse: '2').timeline;
    expect(second.events.map((e) => e.lyric).join(), _verse2 + _ending);
    final reverse = Timeline(
      score,
      plan: PerformancePlan.verses(score, ['2', '1']),
    );
    expect(
      reverse.events.map((e) => e.lyric).join(),
      _verse2 + _ending + _verse1 + _ending,
    );
    final tail = Timeline(
      score,
      plan: PerformancePlan(const [PerformanceSection(17, 25, verse: '2')]),
    );
    expect(tail.events.map((e) => e.lyric).join(), _ending.substring(2));
    final strict = CantusController(
      score,
      verse: '2',
      reuseSharedEndings: false,
    );
    expect(strict.timeline.events.map((e) => e.lyric).join(), _verse2);
    expect(
      Timeline(score, verse: '3').events.every((e) => e.lyric.isEmpty),
      isTrue,
    );
  });
}
