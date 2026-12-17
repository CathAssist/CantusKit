import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:cantus_flutter/src/shared/cache.dart';
import 'package:cantus_flutter/src/shared/reflow.dart';
import 'package:cantus_flutter/src/shared/system.dart'
    show HighlightClock, PlayheadPainter;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Score _repeated({bool full = false}) {
  // An unpaired stop has no visible output, but needs the full link pass.
  final marks = full ? '<notations><slur type="stop"/></notations>' : '';
  final xml = StringBuffer('<score-partwise><part id="P">');
  for (var bar = 0; bar < 36; bar++) {
    final fifths = (bar % 6 == 3) ? 1 : 0;
    xml.write(
      '''<measure number="M$bar">
      <attributes><divisions>2</divisions><key><fifths>$fifths</fifths></key>
      <time><beats>4</beats><beat-type>4</beat-type></time></attributes>
      <harmony><root><root-step>G</root-step></root><kind>major</kind></harmony>''',
    );
    for (var n = 0; n < 8; n++) {
      final sharp = n == 0 && bar % 3 == 0 ? 1 : 0;
      final word = bar % 6 == 2 ? 'long word' : 'a';
      xml.write('''<note id="n${bar}_$n">
        <pitch><step>F</step><alter>$sharp</alter><octave>4</octave></pitch>
        <duration>1</duration><type>eighth</type>
        ${n == 0 && bar == 0 ? marks : ''}
        ${n == 0 && bar == 18 ? '<notations><fermata/></notations>' : ''}
        <lyric number="1"><text>$word</text></lyric>
        <lyric number="2"><text>b</text></lyric></note>''');
    }
    xml.write('</measure>');
  }
  return readMusicXml((xml..write('</part></score-partwise>')).toString());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final score = _repeated();
  final full = _repeated(full: true);
  for (final staff in [false, true]) {
    testWidgets(
      '${staff ? "staff" : "numbered"} cursor follows split bars and seeks',
      (tester) async {
        final timeline = Timeline(score);
        final clock = ValueNotifier(Duration.zero);
        final scroll = ScrollController();
        addTearDown(clock.dispose);
        addTearDown(scroll.dispose);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.binding.setSurfaceSize(const Size(164, 210));
        Future<void> show({bool follow = true}) => tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: staff
                ? StaffView(
                    score: score,
                    position: clock,
                    followPlayback: follow,
                    timeline: timeline,
                    scrollController: scroll,
                    showHeader: false,
                  )
                : JianpuView(
                    score: score,
                    position: clock,
                    followPlayback: follow,
                    timeline: timeline,
                    scrollController: scroll,
                    showHeader: false,
                  ),
          ),
        );
        await show();
        await tester.pumpAndSettle();
        final layers = find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is PlayheadPainter,
        );
        final cursors = <Rect>[];
        final bars = <Rect>[];
        Future<void> seek(Duration at) async {
          clock.value = at;
          await tester.pumpAndSettle();
          cursors.clear();
          bars.clear();
          for (final widget in tester.widgetList<CustomPaint>(layers)) {
            final canvas = TestRecordingCanvas();
            final layer = find.byWidget(widget);
            final origin = tester.getTopLeft(layer);
            widget.painter!.paint(canvas, tester.getSize(layer));
            for (final call in canvas.invocations) {
              final arg = call.invocation.positionalArguments.first;
              if (arg is RRect) cursors.add(arg.outerRect.shift(origin));
              if (arg is Rect) bars.add(arg.shift(origin));
            }
          }
          if (at == timeline.duration) {
            expect(cursors, isEmpty);
            expect(bars, isEmpty);
            return;
          }
          final bar = bars.single;
          final line = cursors.single;
          expect(line.top, bar.top);
          expect(line.bottom, bar.bottom);
          expect(bar.contains(line.center), isTrue);
          expect(line.top, inInclusiveRange(0, 210));
          expect(line.width, lessThan(bar.width));
        }

        final first =
            (tester.widget<CustomPaint>(layers.first).painter!
                    as PlayheadPainter)
                .system;
        expect(first.lastTick, lessThan(7));
        await seek(Duration.zero);
        final x = cursors.single.center.dx;
        await seek(const Duration(milliseconds: 125));
        expect(cursors.single.center.dx, greaterThan(x));
        final next = timeline.events[first.lastTick + 1];
        await seek(next.start - const Duration(microseconds: 1));
        expect(scroll.offset, 0);
        // A seek back before the first animation frame must supersede
        // the pending scroll, even if the new target is still visible.
        clock.value = next.start;
        await tester.pump();
        await seek(Duration.zero);
        expect(scroll.offset, 0);
        await seek(next.start);
        expect(cursors.single.center.dx, lessThan(100));
        await seek(timeline.visits.last.start);
        expect(scroll.offset, greaterThan(210));
        await seek(Duration.zero);
        expect(scroll.offset, 0);
        clock.value = next.start;
        await tester.pump();
        await show(follow: false);
        await tester.pumpAndSettle();
        expect(scroll.offset, 0);
        await seek(timeline.duration);
      },
    );

    test(
      'deferred ${staff ? "staff" : "numbered"} rows match full engraving',
      () {
        // Bar 18 differs from bar 12 only by a fermata. Its height must
        // remain distinct even before the lazy row is materialized.
        final patterns = measurePatterns(score)!;
        expect(patterns[18], isNot(patterns[12]));
        expect(patterns[24], patterns[12]);
        expect(measurePatterns(full), isNull);
        final timeline = Timeline(score);
        for (final width in [140.0, 630.0]) {
          List<ScoreSystem> layout(Score s) => staff
              ? StaffLayout(s, width: width).systems
              : JianpuLayout(s, width: width).systems;
          final rows = layout(score);
          final reference = layout(full);
          final index = SystemIndex(rows);
          expect(index.metrics, SystemIndex(reference).metrics);
          expect(() => rows.clear(), throwsUnsupportedError);
          // Materialize out of order, as after a late seek and a scroll up.
          for (var i = rows.length - 1; i >= 0; i--) {
            final row = rows[i];
            expect(row, same(rows[i]));
            expect(row.size, reference[i].size);
            expect(
              row.harmonies.map((h) => (h.rect, h.measure, h.tick, h.text)),
              reference[i].harmonies.map(
                (h) => (h.rect, h.measure, h.tick, h.text),
              ),
            );
            final expected = reference[i].hits;
            expect(row.hits.length, expected.length);
            for (var j = 0; j < row.hits.length; j++) {
              final h = row.hits[j], e = expected[j];
              Object? symbol(ScoreHit h) => switch (h) {
                StaffHit(:final symbol) => symbol,
                JianpuHit(:final symbol) => symbol,
                _ => throw StateError('Missing notation'),
              };
              expect(
                (h.rect, h.note.id, h.measure, h.tick, h.lyricLine, symbol(h)),
                (e.rect, e.note.id, e.measure, e.tick, e.lyricLine, symbol(e)),
              );
              if (h.lyricLine == null) {
                expect(h.positionIn(timeline), isNotNull);
              }
            }
          }
        }
      },
    );
  }

  test('clock sees releases without attacks, gaps, and backward seeks', () {
    final s = readMusicXml(
      '''<score-partwise><part id="P"><measure>
      <attributes><divisions>1</divisions></attributes><sound tempo="60"/>
      <note><rest/><duration>1</duration></note><forward><duration>1</duration></forward>
      <note><rest/><duration>1</duration></note></measure></part></score-partwise>''',
    );
    final timeline = Timeline(s);
    final input = ValueNotifier(Duration.zero);
    final clock = HighlightClock(timeline, input);
    final changes = <int>[];
    clock.addListener(() => changes.add(clock.value.inMilliseconds));
    for (final ms in [
      500,
      999,
      1000,
      1300,
      2000,
      2300,
      1200,
      100,
      3000,
      4000,
      2200,
    ]) {
      input.value = Duration(milliseconds: ms);
    }
    expect(changes, [1000, 2000, 1200, 100, 3000, 2200]);
    clock.dispose();
    input.dispose();
  });

  testWidgets(
    'view reuses only matching layouts and releases them on pressure',
    (tester) async {
      Future<JianpuSystem> show({
        double scale = 1,
        JianpuStyle style = const JianpuStyle(),
      }) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: JianpuView(score: score, scale: scale, style: style),
          ),
        );
        await tester.pumpAndSettle();
        final painter = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<JianpuSystemPainter>()
            .first;
        return painter.system;
      }

      final original = await show();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: StaffView(score: score),
        ),
      );
      expect(await show(), same(original));
      final large = await show(scale: 1.4);
      expect(large, isNot(same(original)));
      expect(await show(), same(original));
      expect(
        await show(style: const JianpuStyle(octaveShift: 1)),
        isNot(same(original)),
      );
      ScoreRenderCache.instance.didHaveMemoryPressure();
      expect(await show(), isNot(same(original)));
    },
  );
}
