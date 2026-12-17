import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../testdata/support/grace_scores.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('tapping a syllable includes the leading graces for that visit', () {
    final s = readMusicXml(
      File('../../testdata/grace/staendchen.musicxml').readAsStringSync(),
    );
    final t = Timeline(s);
    final group = t
        .eventsInMeasure(20)
        .where((e) => e.note.length == 0 && e.lyric.isNotEmpty);
    expect(group.map((e) => e.lyric), ['in', 'in', 'ken', 'ken']);
    for (final systems in <List<ScoreSystem<ScoreHit>>>[
      JianpuLayout(s, width: 358).systems,
      StaffLayout(s, width: 358).systems,
    ]) {
      final hits = systems.expand((row) => row.hits);
      for (final first in [group.first, group.elementAt(2)]) {
        final syllable = hits.singleWhere(
          (hit) =>
              hit.note.id == first.lyricSourceId &&
              hit.lyricLine == t.lyricLineOf(first),
        );
        final principal = hits.singleWhere(
          (hit) =>
              hit.note.id == first.lyricSourceId &&
              hit.lyricLine == null &&
              hit.tick == first.note.start,
        );
        final attack = principal.positionIn(t, near: first.start)!;
        expect(attack, greaterThan(first.start));
        expect(syllable.positionIn(t, near: attack), first.start);
        expect(syllable.positionIn(t), first.start);
      }
    }
  });

  test('automatic lyrics distinguish grace columns at the same tick', () {
    String part(String id, int at) {
      String syllable(int index) =>
          index == at ? '<lyric><text>A</text></lyric>' : '';
      return '''<part id="$id"><measure><attributes><divisions>1</divisions></attributes>
        <note><grace/><pitch><step>D</step><octave>4</octave></pitch>${syllable(0)}</note>
        <note><grace/><pitch><step>E</step><octave>4</octave></pitch>${syllable(1)}</note>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration>${syllable(2)}</note>
        </measure></part>''';
    }

    for (final at in [0, 1, 2]) {
      final score = readMusicXml(
        '<score-partwise>${part("a", 0)}${part("b", at)}</score-partwise>',
      );
      final expected = at == 0 ? score.voices.first : null;
      expect(StaffLayout(score, width: 390).lyricVoice, expected);
      expect(JianpuLayout(score, width: 390).lyricVoice, expected);
    }
  });

  test('grace lyrics use full-size spacing even at narrow widths', () {
    final score = readMusicXml("""
      <score-partwise><part id="P"><measure>
        <attributes><divisions>1</divisions></attributes>
        <note><grace/><pitch><step>D</step><octave>4</octave></pitch>
          <lyric><text>before</text></lyric></note>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration>
          <lyric><text>after</text></lyric></note>
      </measure></part></score-partwise>""");
    final words = JianpuLayout(
      score,
      width: 210,
    ).systems.single.hits.where((h) => h.lyricLine != null);
    expect(words.first.rect.left, greaterThanOrEqualTo(0));
    expect(words.first.rect.right, lessThanOrEqualTo(words.last.rect.left));
  });

  for (final entry in graceScores.entries) {
    final name = entry.key;
    final s = readMusicXml(
      File('../../testdata/grace/$name.musicxml').readAsStringSync(),
    );
    final t = Timeline(s);
    for (final width in [288.0, 740.0]) {
      test(
        '$name: reduced grace targets, principal columns and clefs at $width',
        () {
          final staff = StaffLayout(s, width: width).systems;
          final digits = JianpuLayout(s, width: width).systems;
          for (final systems in <List<ScoreSystem<ScoreHit>>>[digits, staff]) {
            final ids = <String>{};
            for (final system in systems) {
              final hits = system.hits.where(
                (h) => h.lyricLine == null && h.tick == h.note.start,
              );
              for (final g in hits.where((h) => h.note.length == 0)) {
                expect(ids.add(g.note.id), isTrue);
                expect(system.hitTest(g.rect.center), same(g));
                expect(g.rect.left, greaterThanOrEqualTo(0));
                expect(g.rect.right, lessThanOrEqualTo(width));
                final main = hits.firstWhere(
                  (h) =>
                      h.measure == g.measure &&
                      h.tick == g.tick &&
                      h.note.voice == g.note.voice &&
                      h.note.length > 0,
                );
                expect(g.rect.right, lessThanOrEqualTo(main.rect.left + .001));
                expect(g.rect.height, lessThan(main.rect.height));
                final at = g.positionIn(t)!;
                expect(
                  t.activeAt(at).map((e) => e.note.id),
                  contains(g.note.id),
                );
                if (g is JianpuHit) {
                  expect(g.rect.center.dy, lessThan(main.rect.center.dy));
                }
                if (g is StaffHit && s.notation[g.note.id]!.beams.isNotEmpty) {
                  expect(g.symbol!.beamed, isTrue);
                }
              }
            }
            expect(ids, hasLength(entry.value.printed));
          }
          final heads = staff
              .expand((row) => row.hits)
              .where((h) => h.symbol != null);
          if (name == 'fuer-elise') {
            // The same E4 moves from the second ledger line to the bottom line.
            final e4 = heads.where(
              (h) =>
                  h.measure == 13 &&
                  h.note.voice.staff == '2' &&
                  h.note.pitch?.step == 'E' &&
                  h.note.pitch?.octave == 4,
            );
            expect(e4.map((h) => h.symbol!.step), [12, 0]);
          }
          if (name == 'ave-maria') {
            final piano = heads.where(
              (h) =>
                  h.measure == 15 &&
                  h.note.voice.part == 'P2' &&
                  h.note.voice.staff == '1',
            );
            expect(
              piano.where((h) => h.tick == 20).map((h) => h.symbol!.step),
              [-1, -3],
            );
            expect(
              piano.where((h) => h.tick == 28).map((h) => h.symbol!.step),
              [9, 6],
            );
          }
        },
      );
    }
  }
}
