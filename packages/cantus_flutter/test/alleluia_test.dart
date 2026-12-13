import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'jianpu_token.dart';

const _prefix = '../../testdata/alleluia/姜震-福音前欢呼·阿肋路亚（C）';

// Transcribed from the two systems on the numbered PDF. An underscore in
// the lyric row is a continuation with no new character at that note.
const _printed = [
  [
    '3._ 2__ 1_ 2._ 1__ ,7_',
    '1_ ,7_ ,6_ ,5.',
    ',6_ ,7_ 1_ ,5.',
    ',6_ ,7_ 1_ 2.',
    '3._ 2__ 1_ 2._ 1__ ,7_',
    '1_ ,7_ ,6_ ,5.',
    ',6 4_ 3 2_',
    '1. 1.',
  ],
  [
    ',5._ ,4__ ,3_ ,4._ ,3__ ,2_',
    ',3_ ,2_ ,1_ ,3.',
    ',4. ,3.',
    '♯,4. ,5.',
    ',5._ ,4__ ,3_ ,4._ ,3__ ,2_',
    ',3_ ,2_ ,1_ ,3.',
    ',4 ,6_ 1 ,7_',
    ',5. ,5.',
  ],
  [
    ',1. ,,7.',
    ',,6. ,1.',
    ',1. ,1.',
    ',1. ,1 ,,7_',
    ',1. ,,7.',
    ',,6. ,1.',
    ',1 ,1_ ,5 ,4_',
    ',3. ,3.',
  ],
  [
    ',,1. ,,5.',
    ',,6. ,,5.',
    ',,4. ,,5 ,,3_',
    ',,2. ,,5.',
    ',,1. ,,5.',
    ',,6. ,,5.',
    ',,4 ,,4_ ,,5 ,,5_',
    ',1. ,1.',
  ],
];
const _words = [
  '赞美主赞美主',
  '阿肋路亚',
  '阿肋路亚',
  '阿肋路亚',
  '赞美主赞美主',
  '阿肋路亚',
  '阿肋路_',
  '亚_',
];

// Replay the actual overlay of each mounted system, including the last row.
Iterable<ScoreHit> _highlighted(WidgetTester tester) sync* {
  final rows = find.byWidgetPredicate(
    (w) =>
        w is CustomPaint &&
        (w.painter is JianpuSystemPainter || w.painter is StaffSystemPainter),
  );
  for (final row in rows.evaluate()) {
    final ScoreSystem<ScoreHit> system =
        switch ((row.widget as CustomPaint).painter!) {
          JianpuSystemPainter(:final system) => system,
          StaffSystemPainter(:final system) => system,
          _ => throw StateError('Unexpected score painter'),
        };
    final stack = find
        .ancestor(of: find.byWidget(row.widget), matching: find.byType(Stack))
        .first;
    final overlay = find
        .descendant(of: stack, matching: find.byType(CustomPaint))
        .last;
    final canvas = TestRecordingCanvas();
    tester.widget<CustomPaint>(overlay).painter!.paint(canvas, system.size);
    for (final call in canvas.invocations) {
      if (call.invocation.memberName != #drawRRect) continue;
      final box = call.invocation.positionalArguments.first as RRect;
      yield system.hits.singleWhere((h) => box.contains(h.rect.center));
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final score = readMusicXml(File('$_prefix.musicxml').readAsStringSync());
  final timeline = Timeline(score);
  final lead = score.voices.first;

  for (final width in [288.0, 358.0, 740.0, 944.0]) {
    test('PDF bars and printed lyric anchors at $width px', () {
      final numbered = JianpuLayout(
        score,
        width: width,
        lyricMode: JianpuLyricMode.perVoice,
      );
      final staff = StaffLayout(score, width: width);
      expect(numbered.voices, hasLength(_printed.length));
      final digits = numbered.systems
          .expand((s) => s.hits)
          .where((h) => h.symbol != null);
      for (final (i, voice) in numbered.voices.indexed) {
        for (final (m, bar) in _printed[i].indexed) {
          final notes = digits.where(
            (h) => h.measure == m && h.note.voice == voice,
          );
          expect(
            notes.map(jianpuToken).join(' '),
            bar,
            reason: '${voice.part} bar ${m + 1}',
          );
        }
      }
      for (final systems in <List<ScoreSystem<ScoreHit>>>[
        numbered.systems,
        staff.systems,
      ]) {
        final hits = systems.expand((s) => s.hits);
        expect(
          hits.where((h) => h.lyricLine == null).map((h) => h.note.id),
          unorderedEquals(timeline.events.map((e) => e.note.id)),
        );
        final words = hits.where((h) => h.lyricLine != null);
        expect(words, hasLength(32));
        final anchors = {
          for (final h in words) h.note.id: h.note.lyrics[h.lyricLine]!.text,
        };
        for (final (m, text) in _words.indexed) {
          final melody = hits.where(
            (h) =>
                h.note.voice == lead && h.measure == m && h.lyricLine == null,
          );
          expect(melody.map((h) => anchors[h.note.id] ?? '_').join(), text);
        }
        for (final system in systems) {
          for (final word in system.hits.where((h) => h.lyricLine != null)) {
            expect(system.hitTest(word.rect.center), same(word));
            final at = word.positionIn(timeline)!;
            final sung = timeline
                .activeAt(at)
                .singleWhere((e) => e.note.voice == lead);
            expect(sung.lyricSourceId, word.note.id);
            expect(timeline.lyricLineOf(sung), word.lyricLine);
          }
        }
      }
    });
  }

  for (final staff in [false, true]) {
    final name = staff ? 'staff' : 'numbered';
    testWidgets('$name shows a single composer credit', (tester) async {
      await tester.pumpWidget(
        Localizations(
          locale: const Locale('zh'),
          delegates: const [DefaultWidgetsLocalizations.delegate],
          child: staff ? StaffView(score: score) : JianpuView(score: score),
        ),
      );
      expect(find.text('作曲：姜震'), findsOneWidget);
    });
  }

  for (final (name, mode) in [
    ('numbered', JianpuLyricMode.automatic),
    ('numbered per voice', JianpuLyricMode.perVoice),
    ('staff', null),
  ]) {
    testWidgets('$name moves the note highlight while holding 路 and 亚', (
      tester,
    ) async {
      final clock = ValueNotifier(Duration.zero);
      addTearDown(clock.dispose);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(820, 2400));
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: mode == null
              ? StaffView(score: score, timeline: timeline, position: clock)
              : JianpuView(
                  score: score,
                  timeline: timeline,
                  position: clock,
                  lyricMode: mode,
                ),
        ),
      );
      for (final (ms, bar, tick, anchor, text) in [
        (29250, 7, 720, 720, '路'),
        (30750, 7, 1200, 720, '路'),
        (31500, 8, 0, 0, '亚'),
        (33750, 8, 720, 0, '亚'),
        (35999, 8, 720, 0, '亚'),
      ]) {
        clock.value = Duration(milliseconds: ms);
        await tester.pump();
        final selected = _highlighted(
          tester,
        ).where((h) => h.note.voice == lead).toList();
        final note = selected.singleWhere((h) => h.lyricLine == null);
        expect((note.measure + 1, note.tick), (bar, tick));
        final lyrics = selected.where((h) => h.lyricLine != null);
        expect(
          lyrics.map(
            (h) => (h.measure + 1, h.tick, h.note.lyrics[h.lyricLine]!.text),
          ),
          [(bar, anchor, text)],
          reason: '$ms ms',
        );
      }
      clock.value = timeline.duration;
      await tester.pump();
      expect(_highlighted(tester), isEmpty);
    });
  }
}
