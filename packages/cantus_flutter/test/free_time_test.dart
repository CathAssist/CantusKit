import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'highlighted_hits.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final score = readMusicXml(
    File('../../testdata/support/free_time.musicxml').readAsStringSync(),
  );
  final timeline = Timeline(score);
  for (final width in [320.0, 820.0]) {
    test('recitation lyrics and note targets stay aligned at $width', () {
      final staff = StaffLayout(score, width: width);
      final numbers = JianpuLayout(score, width: width);
      final breves = staff.systems
          .expand((s) => s.hits)
          .where((h) => h.symbol?.type == 'breve');
      expect(breves.map((h) => h.note.id), ['phrase', 'pause']);
      expect(breves.every((h) => h.symbol!.stemUp == null), isTrue);
      expect(breves.last.symbol!.step, isNull);
      final held = numbers.systems
          .expand((s) => s.hits)
          .where((h) => h.note.id == 'phrase' && h.symbol != null);
      expect(held, hasLength(8));
      expect(held.skip(1).every((h) => h.symbol!.digit == '–'), isTrue);

      for (final systems in <List<ScoreSystem<ScoreHit>>>[
        staff.systems,
        numbers.systems,
      ]) {
        final phrases = <ScoreHit>[];
        for (final system in systems) {
          for (final h in system.hits) {
            if (h.note.id != 'phrase' || h.lyricLine == null) continue;
            expect(h.rect.left, greaterThanOrEqualTo(0));
            expect(h.rect.right, lessThanOrEqualTo(width));
            expect(system.hitTest(h.rect.center), same(h));
            phrases.add(h);
          }
        }
        expect(phrases, hasLength(4));
        for (final h in phrases) {
          final line = int.parse(h.lyricLine!);
          final at = h.positionIn(timeline)!;
          expect(at.inMilliseconds, 500 + (line - 1) * 5000);
        }
      }
    });
  }

  for (final staff in [false, true]) {
    testWidgets(
      '${staff ? "Staff" : "Jianpu"} highlights one whole verse until the next note',
      (tester) async {
        final clock = ValueNotifier(Duration.zero);
        addTearDown(clock.dispose);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: staff
                ? StaffView(score: score, timeline: timeline, position: clock)
                : JianpuView(score: score, timeline: timeline, position: clock),
          ),
        );
        for (final (ms, expected) in [
          (500, '晨风吹过山谷'),
          (4499, '晨风吹过山谷'),
          (4500, '风'),
          (5000, '听'),
          (5500, '白云飘向远方'),
          (20499, '听'),
        ]) {
          clock.value = Duration(milliseconds: ms);
          await tester.pump();
          final words = highlightedHits(
            tester,
          ).where((h) => h.lyricLine != null);
          expect(words.map((h) => h.note.lyrics[h.lyricLine]!.text), [
            expected,
          ]);
        }
        clock.value = timeline.duration;
        await tester.pump();
        expect(highlightedHits(tester), isEmpty);
      },
    );
  }
}
