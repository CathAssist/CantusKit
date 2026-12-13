import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'jianpu_token.dart';

// Transcribed from the numbered PDF. Index zero is the half-beat pickup.
// A blank first beat before a chord change is represented by an underscore.
const _bars = [
  (',3_', ''),
  ('1 1_ ,6_', 'Em'),
  (',7. ,5_', 'D'),
  (',6_ ,6_ ,5_ ,4_', 'C'),
  (',3 –', 'G'),
  (',6 ,7', '_ Em'),
  ('1 1_ ,6_', 'G'),
  ('1 2', 'Am'),
  (',7 –', 'B'),
  ('1 1_ ,6_', 'Em'),
  (',7 ,7', 'D'),
  (',6_ ,6_ ,5_ ,4_', '_ C'),
  (',5 –', 'D'),
  ('3_ 2_ 1_ ,7_', 'B'),
  ('1 –', 'Em'),
  ('4 4_ 3_', 'C'),
  ('2 1_ 2_', 'D Em'),
  ('3 3', 'G'),
  ('2_ 1 1_', 'Em'),
  (',6_ 1_ 1_ 3_', 'Am'),
  ('2 4_ 2_', 'D'),
  ('3 3', '_ G'),
  ('2_ 1 1_', 'Em'),
  (',6_ 1_ 1_ ,7_', 'Am D'),
  ('1 0', 'G'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final score = readMusicXml(
    File('../../testdata/father/父亲啊父亲.musicxml').readAsStringSync(),
  );
  final timeline = Timeline(
    score,
    plan: PerformancePlan.verses(score, ['1', '2']),
  );
  const style = JianpuStyle(octaveShift: 1);
  final expected = [
    for (final (i, bar) in _bars.indexed)
      for (final (beat, text) in bar.$2.split(' ').indexed)
        if (text != '' && text != '_') (i, beat * score.ticksPerQuarter, text),
  ];

  for (final width in [288.0, 358.0, 740.0, 944.0]) {
    test('PDF bars, chord boxes and verse targets at $width px', () {
      final numbered = JianpuLayout(score, width: width, style: style).systems;
      final staff = StaffLayout(score, width: width).systems;
      final digits = numbered
          .expand((s) => s.hits)
          .where((h) => h.symbol != null);
      for (final (measure, bar) in _bars.indexed) {
        expect(
          digits.where((h) => h.measure == measure).map(jianpuToken).join(' '),
          bar.$1,
          reason: 'PDF bar $measure',
        );
      }
      final notes = staff.expand((s) => s.hits).where((h) => h.symbol != null);
      expect(
        notes.map((h) => h.note.id),
        digits.where((h) => h.tick == h.note.start).map((h) => h.note.id),
      );
      expect(notes.first.symbol!.step, -10); // B2 under the written G clef.
      for (final systems in <List<ScoreSystem<ScoreHit>>>[numbered, staff]) {
        final labels = systems.expand((s) => s.harmonies);
        expect(
          labels.map((h) => (h.measure, h.tick, h.text)),
          orderedEquals(expected),
        );
        final words = systems
            .expand((s) => s.hits)
            .where((h) => h.lyricLine != null);
        expect(words, hasLength(100));
        for (final word in words) {
          final at = word.positionIn(timeline)!;
          final sung = timeline.activeAt(at).single;
          expect(sung.lyricSourceId, word.note.id);
          expect(timeline.lyricLineOf(sung), word.lyricLine);
          expect(sung.lyric, word.note.lyrics[word.lyricLine]!.text);
        }
        final common = words.firstWhere(
          (h) => h.measure == 16 && h.tick == 480,
        );
        expect(
          common.positionIn(timeline),
          const Duration(milliseconds: 23625),
        );
        expect(
          common.positionIn(timeline, near: const Duration(seconds: 59)),
          const Duration(seconds: 60),
        );

        for (final system in systems) {
          final area = (Offset.zero & system.size).inflate(.01);
          for (final hit in system.hits) {
            expect(area.contains(hit.rect.topLeft), isTrue);
            expect(area.contains(hit.rect.bottomRight), isTrue);
            expect(system.hitTest(hit.rect.center), same(hit));
          }
          for (final (i, label) in system.harmonies.indexed) {
            expect(area.contains(label.rect.topLeft), isTrue);
            expect(area.contains(label.rect.bottomRight), isTrue);
            if (i > 0) {
              expect(
                label.rect.left,
                greaterThan(system.harmonies[i - 1].rect.right),
              );
            }
            final note = system.hits.singleWhere(
              (h) =>
                  h.measure == label.measure &&
                  h.tick == label.tick &&
                  h.lyricLine == null,
            );
            expect(label.rect.center.dx, closeTo(note.rect.center.dx, .01));
            expect(
              system.hits.every((h) => label.rect.bottom < h.rect.top),
              isTrue,
            );
          }
        }
      }
    });
  }

  test(
    'octave changes affect only pitched digits and leave playback intact',
    () {
      final before = Timeline(score).soundingNotes;
      for (final shift in [-1, 0, 1]) {
        final digits = JianpuLayout(
          score,
          width: 350,
          style: JianpuStyle(octaveShift: shift),
        ).systems.expand((s) => s.hits).map((h) => h.symbol).nonNulls;
        expect(digits.first.octave, -2 + shift);
        expect(digits.elementAt(1).octave, -1 + shift);
        expect(
          digits
              .where((s) => s.digit == '0' || s.digit == '–')
              .map((s) => s.octave),
          everyElement(0),
        );
      }
      expect(Timeline(score).soundingNotes, orderedEquals(before));
      expect(before.first.midi, 47);
    },
  );
}
