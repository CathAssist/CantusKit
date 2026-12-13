import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'highlighted_hits.dart';
import 'jianpu_token.dart';

// Transcribed from the numbered PDF. Each lyric slot covers one written
// note or rest, excluding duration dashes. '_' marks a rest or a tied note.
const _bars = [
  (',5 1_ ,7 1.', '停下脚步'),
  (',4 1_ ,7 1.', '回头想想'),
  (',5 2_ 1 ,7.', '找寻梦的'),
  (',5 – – 0', '芽_'),
  (',5 1_ ,7 1.', '是否记得'),
  (',4 1_ ,7 1.', '最初渴望'),
  (',5 2_ 1 ,7.', '划过那刹'),
  ('1 – – 0', '那_'),
  ('4 4_ 4 4.', '梦想在我'),
  ('3 2_ 1 2.', '心中盘旋'),
  ('3 3_ 3 2.', '还迟疑什'),
  ('1 – – 0', '么_'),
  ('2 2_ 2 2.', '天主圣神'),
  ('3 2_ ♯1 2.', '降临心中'),
  ('3 4_ 3 1.', '引领我前'),
  ('2 – – –', '行'),
  ('0 0 0 0_ ,5_', '____在'),
  ('3 3_ 3 4_ 5', '梦开始的地'),
  ('4 – – 0', '方_'),
  ('2_ 2_ 2_ 2 3_ 4', '许我做你的翅'),
  ('3 – – 0', '膀_'),
  ('1_ 1_ 1_ 1 2_ 3', '和你一起自由'),
  ('3. 2. 1', '飞翔用'),
  (',7. ,7 1_ 2_ 3_', '爱陪伴彷徨'),
  ('3 – – 0_ ,5_', '__在'),
  ('3 3_ 3 4_ 5', '梦开始的地'),
  ('4 – – 0', '方_'),
  ('2_ 2_ 2_ 6 5_ 4', '承诺做你的翅'),
  ('3 – – 0', '膀_'),
  ('1_ 1_ 1_ 1 2_ 3', '和你一起自由'),
  ('3. 2. 1', '飞翔用'),
  (',7. 4 3_ 2', '心打造天'),
  ('1 – – –', '堂'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final score = readMusicXml(
    File('../../testdata/dream/梦开始的地方.musicxml').readAsStringSync(),
  );
  final timeline = Timeline(score);

  for (final width in [288.0, 358.0, 740.0, 944.0]) {
    test('PDF notation, rests and lyric targets at $width px', () {
      final numbered = JianpuLayout(score, width: width).systems;
      final staff = StaffLayout(score, width: width).systems;
      final digits = numbered
          .expand((s) => s.hits)
          .where((h) => h.symbol != null);
      for (final (m, bar) in _bars.indexed) {
        expect(
          digits.where((h) => h.measure == m).map(jianpuToken).join(' '),
          bar.$1,
          reason: 'PDF bar ${m + 1}',
        );
      }
      final signs = staff
          .expand((s) => s.hits)
          .where((h) => h.symbol?.accidental != null);
      expect(signs.map((h) => (h.measure + 1, h.tick, h.symbol!.accidental)), [
        (14, 720, 1),
        (15, 1200, 0),
      ]);
      for (final systems in <List<ScoreSystem<ScoreHit>>>[numbered, staff]) {
        final hits = systems.expand((s) => s.hits);
        final notes = hits.where(
          (h) => h.lyricLine == null && h.tick == h.note.start,
        );
        expect(
          notes.map((h) => h.note.id),
          timeline.events.map((e) => e.note.id),
        );
        final words = hits.where((h) => h.lyricLine != null);
        expect(words, hasLength(108));
        final anchors = {
          for (final h in words) h.note.id: h.note.lyrics[h.lyricLine]!.text,
        };
        for (final (m, bar) in _bars.indexed) {
          final row = notes.where((h) => h.measure == m);
          expect(
            row.map((h) => anchors[h.note.id] ?? '_').join(),
            bar.$2,
            reason: 'lyrics in bar ${m + 1}',
          );
        }
        for (final system in systems) {
          for (final word in system.hits.where((h) => h.lyricLine != null)) {
            expect(system.hitTest(word.rect.center), same(word));
            final event = timeline.activeAt(word.positionIn(timeline)!).single;
            expect(event.lyricSourceId, word.note.id);
            expect(timeline.lyricLineOf(event), word.lyricLine);
          }
        }
      }
    });
  }

  for (final staff in [false, true]) {
    final name = staff ? 'staff' : 'numbered';
    testWidgets('$name shows both credits and follows 想想, 徨 and the rest', (
      tester,
    ) async {
      final clock = ValueNotifier(Duration.zero);
      addTearDown(clock.dispose);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(390, 4000));
      await tester.pumpWidget(
        Localizations(
          locale: const Locale('zh'),
          delegates: const [DefaultWidgetsLocalizations.delegate],
          child: staff
              ? StaffView(score: score, timeline: timeline, position: clock)
              : JianpuView(score: score, timeline: timeline, position: clock),
        ),
      );
      expect(find.text('作词：林育如\n作曲：张宗德'), findsOneWidget);
      // The two 想 characters have distinct anchors. The tied E4 has one.
      for (final (ms, note, word) in [
        (2640, (2, 720), (2, 720, '想')),
        (3120, (2, 1200), (2, 1200, '想')),
        (45840, (24, 1680), (24, 1680, '徨')),
        (46080, (25, 0), (24, 1680, '徨')),
        (47519, (25, 0), (24, 1680, '徨')),
        (47520, (25, 1440), null),
        (47760, (25, 1680), (25, 1680, '在')),
        (63359, (33, 0), (33, 0, '堂')),
      ]) {
        clock.value = Duration(milliseconds: ms);
        await tester.pump();
        final selected = highlightedHits(tester).toList();
        final notes = selected.where((h) => h.lyricLine == null);
        // Numbered notation also highlights the dashes of a sustained note.
        final head = notes.singleWhere((h) => h.tick == h.note.start);
        expect((head.measure + 1, head.tick), note, reason: '$ms ms');
        expect(notes.map((h) => h.note.id), everyElement(head.note.id));
        final words = selected.where((h) => h.lyricLine != null);
        expect(
          words.map(
            (h) => (h.measure + 1, h.tick, h.note.lyrics[h.lyricLine]!.text),
          ),
          [?word],
          reason: '$ms ms',
        );
      }
      clock.value = timeline.duration;
      await tester.pump();
      expect(highlightedHits(tester), isEmpty);
    });
  }
}
