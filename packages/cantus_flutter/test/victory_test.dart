import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'highlighted_hits.dart';
import 'jianpu_token.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final score = readMusicXml(
    File('../../testdata/victory/我已经战胜了世界中文版合唱谱.musicxml').readAsStringSync(),
  );
  final timeline = Timeline(score);
  final rows = {
    for (final line in ['part1verse1', 'part1verse2'])
      line: Timeline(score, verse: line),
  };
  final written = timeline.events.map((e) => e.note.id).toSet();

  for (final width in [288.0, 358.0, 740.0, 944.0]) {
    test('all notes and named lyric targets survive reflow at $width px', () {
      final digits = JianpuLayout(score, width: width);
      final staff = StaffLayout(score, width: width);
      expect(digits.lyricVoice, isNull);
      expect(staff.voices, hasLength(4));
      for (final systems in <List<ScoreSystem<ScoreHit>>>[
        digits.systems,
        staff.systems,
      ]) {
        final hits = systems.expand((s) => s.hits);
        final notes = hits.where(
          (h) => h.lyricLine == null && h.tick == h.note.start,
        );
        expect(notes.map((h) => h.note.id), unorderedEquals(written));
        final lyrics = hits.where((h) => h.lyricLine != null);
        expect(lyrics, hasLength(330));
        for (final s in systems) {
          for (final h in s.hits.where((h) => h.lyricLine != null)) {
            final line = h.lyricLine!;
            expect(s.hitTest(h.rect.center), same(h));
            expect(h.rect.left, greaterThanOrEqualTo(0));
            expect(h.rect.right, lessThanOrEqualTo(width + .01));
            final at = h.positionIn(timeline);
            if (at == null) {
              // The PDF prints these three words twice. Neither XML line
              // name is the numeric first pass. Test each named row below.
              expect(h.measure + 1, 86);
              expect(h.note.lyrics[line]!.text, isIn(['我', '已', '战']));
            }
            final selected = at == null ? rows[line]! : timeline;
            final event = selected
                .activeAt(at ?? h.positionIn(selected)!)
                .singleWhere((e) => e.note.id == h.note.id);
            expect(
              (event.lyricSourceId, selected.lyricLineOf(event)),
              (h.note.id, line),
            );
          }
        }
        for (final line in rows.keys) {
          final row = lyrics.where(
            (h) => h.measure == 85 && h.lyricLine == line,
          );
          expect(
            row.map((h) => h.note.lyrics[line]!.text).join(),
            line == 'part1verse1' ? '我已战' : '我已战胜',
          );
        }
      }
    });
  }

  test(
    'PDF bars 13 and 99 in C and E-flat use the correct staff steps and digits',
    () {
      final staff = StaffLayout(score, width: 358).systems;
      final digits = JianpuLayout(score, width: 358).systems;
      final lead = score.voices.first;
      // Printed treble notes on pages 1 and 5. Staff steps start at E4.
      for (final (bar, steps, tokens) in [
        (13, [-2, -1, -2, 3, 2], '1_ 2 1_ 6. 5_'),
        (99, [0, 1, 0, 5, 4, 2], '1_ 2 1_ 6 5_ 3_'),
      ]) {
        bool melody(ScoreHit h) =>
            h.measure == bar - 1 && h.note.voice == lead && h.lyricLine == null;
        expect(
          staff.expand((s) => s.hits).where(melody).map((h) => h.symbol!.step),
          steps,
        );
        expect(
          digits.expand((s) => s.hits).where(melody).map(jianpuToken).join(' '),
          tokens,
        );
      }
      for (final bar in [99, 118]) {
        expect(
          staff.any((s) => s.firstMeasure == bar - 1 && s.firstTick == 0),
          isTrue,
        );
      }
    },
  );

  testWidgets(
    'switching notation keeps both tied lyrics across the 6/8 change',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(390, 1400));
      final clock = ValueNotifier(timeline.visits[117].start);
      addTearDown(clock.dispose);
      for (final staff in [false, true]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: staff
                ? StaffView(score: score, timeline: timeline, position: clock)
                : JianpuView(score: score, timeline: timeline, position: clock),
          ),
        );
        await tester.pumpAndSettle();
        final highlighted = highlightedHits(tester).toList();
        final words = highlighted.where((h) => h.lyricLine != null);
        expect(
          words.map((h) => (h.measure + 1, h.note.lyrics[h.lyricLine]!.text)),
          [(117, '承'), (117, '承')],
        );
        final notes = highlighted.where(
          (h) => h.lyricLine == null && h.tick == h.note.start,
        );
        expect(notes.map((h) => h.measure + 1), [118, 118, 118, 118]);
      }
      clock.value = timeline.duration;
      await tester.pump();
      expect(highlightedHits(tester), isEmpty);
    },
  );
}
