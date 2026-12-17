import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'highlighted_hits.dart';

class _Clock extends ValueNotifier<Duration> {
  _Clock(super.value);
  bool get connected => hasListeners;
}

final _rows = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is JianpuSystemPainter,
);

JianpuSystem _firstRow(WidgetTester tester) =>
    (tester.widget<CustomPaint>(_rows.first).painter! as JianpuSystemPainter)
        .system;

void main() {
  final score = readMusicXml(
    File('../../testdata/advent-entrance/将临期进堂咏和声.musicxml').readAsStringSync(),
  );
  final timeline = Timeline(
    score,
    plan: PerformancePlan.verses(score, ['1', '2', '3']),
  );

  testWidgets(
    'Chinese credits use a left-aligned block with words above music',
    (tester) async {
      for (final (locale, credits) in [
        (const Locale('zh'), '作词：孙静潜\n作曲：李振邦'),
        (const Locale('zh', 'TW'), '作詞：孙静潜\n作曲：李振邦'),
        (const Locale('en'), '孙静潜\n李振邦'),
      ]) {
        await tester.pumpWidget(
          Localizations(
            locale: locale,
            delegates: const [DefaultWidgetsLocalizations.delegate],
            child: JianpuView(score: score),
          ),
        );
        final block = find.text(credits);
        expect(block, findsOneWidget);
        expect(tester.widget<Text>(block).textAlign, TextAlign.left);
        expect(tester.getTopRight(block).dx, closeTo(800 - 16, .1));
      }
    },
  );

  testWidgets('staff credits align unequal names and normalize source labels', (
    tester,
  ) async {
    final s = readMusicXml(
      '''<score-partwise>
      <identification><creator type="composer">李振邦 曲</creator>
      <creator type="lyricist">作词：佚名</creator></identification>
      <part id="P"><measure><attributes><divisions>1</divisions></attributes>
      <note><rest/><duration>4</duration></note></measure></part></score-partwise>''',
    );
    await tester.pumpWidget(
      Localizations(
        locale: const Locale('zh'),
        delegates: const [DefaultWidgetsLocalizations.delegate],
        child: StaffView(score: s),
      ),
    );
    final block = find.text('作词：佚名\n作曲：李振邦');
    expect(tester.widget<Text>(block).textAlign, TextAlign.left);
    expect(tester.getTopRight(block).dx, closeTo(800 - 16, .1));
  });

  testWidgets(
    'audio ticks only repaint on changes and detach on clock replacement',
    (tester) async {
      final s = readMusicXml(
        File('../cantus_core/example/morning.musicxml').readAsStringSync(),
      );
      final t = Timeline(s, plan: PerformancePlan.verses(s, ['1', '2']));
      final first = _Clock(Duration.zero);
      final second = _Clock(t.visits[4].start);
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      Widget view(ValueNotifier<Duration>? clock) => Directionality(
        textDirection: TextDirection.ltr,
        child: JianpuView(
          score: s,
          timeline: clock == null ? null : t,
          position: clock,
        ),
      );
      await tester.pumpWidget(view(first));
      final stack = find
          .ancestor(of: _rows.first, matching: find.byType(Stack))
          .first;
      final layers = find.descendant(
        of: stack,
        matching: find.byType(CustomPaint),
      );
      final overlay = tester.widget<CustomPaint>(layers.last).painter!;
      var repaints = 0;
      void onRepaint() => repaints++;
      overlay.addListener(onRepaint);
      for (var i = 1; i <= 40; i++) {
        first.value = Duration(milliseconds: 15 * i);
      }
      expect(repaints, 0);
      first.value = t.visits[4].start;
      expect(repaints, 1);
      first.value = t.duration;
      expect(repaints, 2);
      overlay.removeListener(onRepaint);
      await tester.pumpWidget(view(second));
      expect(first.connected, isFalse);
      expect(second.connected, isTrue);
      await tester.pumpWidget(view(null));
      expect(second.connected, isFalse);
    },
  );

  testWidgets('an invalid staff detaches until it can reflow', (tester) async {
    final xml = File(
      '../cantus_core/example/morning.musicxml',
    ).readAsStringSync();
    final song = readMusicXml(xml.replaceFirst('<sign>G', '<sign>percussion'));
    final plan = Timeline(song);
    final supported = song.voices.skip(1).toSet();
    final clock = _Clock(Duration.zero);
    addTearDown(clock.dispose);
    final failures = <UnsupportedError>[];
    Future<void> show({Set<Voice>? voices, double scale = 1}) =>
        tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: StaffView(
              score: song,
              timeline: plan,
              position: clock,
              voices: voices,
              scale: scale,
              layoutErrorBuilder: (_, error) {
                failures.add(error);
                return const Text('unsupported');
              },
            ),
          ),
        );
    await show(voices: supported);
    expect(clock.connected, isTrue);
    await show();
    expect(find.text('unsupported'), findsOneWidget);
    expect(clock.connected, isFalse);
    clock.value = plan.visits.last.start;
    await show();
    expect(failures.last, same(failures.first));
    await show(scale: 1.5);
    expect(failures.last, isNot(same(failures.first)));
    await show(voices: supported);
    await tester.pumpAndSettle();
    expect(find.text('unsupported'), findsNothing);
    expect(clock.connected, isTrue);
    expect(highlightedHits(tester).first.measure, plan.visits.last.measure);
    await tester.pumpWidget(StaffView(score: song));
    expect(tester.takeException(), isA<UnsupportedError>());
  });

  testWidgets('an extended syllable highlights the right verse on each pass', (
    tester,
  ) async {
    final choir = readMusicXml(
      File('../cantus_core/example/choir.musicxml').readAsStringSync(),
    );
    final repeats = Timeline(choir);
    final clock = ValueNotifier(Duration.zero);
    addTearDown(clock.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: JianpuView(
          score: choir,
          voices: {choir.voices.first},
          showHeader: false,
          timeline: repeats,
          position: clock,
        ),
      ),
    );
    final row = _firstRow(tester);
    final digit = row.hits.singleWhere(
      (h) => h.note.id == 'S0_1' && h.symbol != null,
    );

    Future<List<Rect>> highlights(Duration at) async {
      clock.value = at;
      await tester.pump();
      expect(_firstRow(tester), same(row));
      final stack = find
          .ancestor(of: _rows.first, matching: find.byType(Stack))
          .first;
      final layers = find.descendant(
        of: stack,
        matching: find.byType(CustomPaint),
      );
      final painter = tester.widget<CustomPaint>(layers.last).painter!;
      final canvas = TestRecordingCanvas();
      painter.paint(canvas, row.size);
      return [
        for (final call in canvas.invocations)
          if (call.invocation.memberName == #drawRRect)
            (call.invocation.positionalArguments.first as RRect).outerRect,
      ];
    }

    for (final (ms, line) in [(320, '1'), (5320, '2')]) {
      final word = row.hits.singleWhere(
        (h) => h.note.id == 'S0_0' && h.lyricLine == line,
      );
      expect(
        await highlights(Duration(milliseconds: ms)),
        unorderedEquals([digit.rect, word.rect]),
      );
    }
    expect(await highlights(repeats.duration), isEmpty);
  });

  testWidgets(
    'switching the shared lyric source keeps the clock and redirects taps',
    (tester) async {
      final clock = ValueNotifier(const Duration(milliseconds: 3500));
      addTearDown(clock.dispose);
      final bass = score.voices.last;
      JianpuHit? last;
      Widget view(Voice v) => Directionality(
        textDirection: TextDirection.ltr,
        child: JianpuView(
          score: score,
          lyricVoice: v,
          timeline: timeline,
          position: clock,
          onTap: (h) => last = h,
        ),
      );
      await tester.pumpWidget(view(score.voices.first));
      final first = _firstRow(tester);
      await tester.pumpWidget(view(bass));
      await tester.pumpAndSettle();
      final row = _firstRow(tester);
      expect(row, isNot(same(first)));
      expect(clock.value, const Duration(milliseconds: 3500));
      final lyrics = row.hits.where((h) => h.lyricLine != null);
      expect(lyrics.every((h) => h.note.voice == bass), isTrue);
      final word = lyrics.first;
      await tester.tapAt(tester.getTopLeft(_rows.first) + word.rect.center);
      await tester.pump();
      expect(last, same(word));
      expect(last!.note.voice, bass);
    },
  );

  testWidgets('tap a verse, seek, rotate, select a voice and scroll', (
    tester,
  ) async {
    final clock = ValueNotifier(Duration.zero);
    addTearDown(clock.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(390, 844));
    JianpuHit? last;
    Widget view(Set<Voice>? voices) => Directionality(
      textDirection: TextDirection.ltr,
      child: JianpuView(
        score: score,
        voices: voices,
        scrollController: scroll,
        timeline: timeline,
        position: clock,
        onTap: (hit) {
          last = hit;
          clock.value = hit.positionIn(timeline, near: clock.value)!;
        },
      ),
    );
    await tester.pumpWidget(view(null));
    expect(find.text('将临期·进堂咏'), findsOneWidget);
    expect(find.text('1 = F'), findsOneWidget);
    final first = _firstRow(tester);
    expect(first.hits.map((h) => h.note.voice).toSet(), hasLength(4));
    expect(
      _rows.evaluate().length,
      lessThan(JianpuLayout(score, width: 358).systems.length),
    );
    final word = first.hits.firstWhere((h) => h.lyricLine == '3');
    await tester.tapAt(tester.getTopLeft(_rows.first) + word.rect.center);
    await tester.pump();
    expect(last, same(word));
    expect(timeline.visitAt(clock.value)!.pass, 3);
    clock.value += const Duration(milliseconds: 100);
    await tester.pump();
    expect(_firstRow(tester), same(first));
    final at = clock.value;
    await tester.binding.setSurfaceSize(const Size(844, 390));
    await tester.pumpAndSettle();
    expect(_firstRow(tester).lastMeasure, greaterThan(first.lastMeasure));
    final visible = {score.voices.first};
    await tester.pumpWidget(view(visible));
    expect(_firstRow(tester).hits.map((h) => h.note.voice).toSet(), visible);
    expect(clock.value, at);
    final row = _firstRow(tester);
    final digit = row.hits.firstWhere((h) => h.symbol?.digit == '2');
    await tester.tapAt(tester.getTopLeft(_rows.first) + digit.rect.center);
    await tester.pump();
    expect(last, same(digit));
    expect(
      timeline.activeAt(clock.value).any((e) => e.note.id == digit.note.id),
      isTrue,
    );
    visible.clear();
    await tester.pumpWidget(view(visible));
    expect(_rows, findsNothing);
    await tester.pumpWidget(view(null));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -330));
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps a partially visible measure anchored through reflow', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(390, 260));
    Widget view(double scale, Set<Voice>? voices) => Directionality(
      textDirection: TextDirection.ltr,
      child: JianpuView(
        score: score,
        scale: scale,
        voices: voices,
        scrollController: scroll,
      ),
    );
    await tester.pumpWidget(view(1, null));
    final layout = JianpuLayout(score, width: 358);
    final row = layout.systems.firstWhere((r) => r.firstMeasure >= 3);
    final top =
        tester.getTopLeft(_rows.first).dy +
        layout.systems
            .takeWhile((r) => r != row)
            .fold<double>(0, (y, r) => y + r.size.height);
    scroll.jumpTo(top + row.size.height * .14);
    await tester.pumpAndSettle();

    void expectVisible() {
      final selected = find.byWidgetPredicate((w) {
        if (w is! CustomPaint || w.painter is! JianpuSystemPainter) {
          return false;
        }
        final group = (w.painter! as JianpuSystemPainter).system;
        return group.firstMeasure <= row.firstMeasure &&
            group.lastMeasure >= row.firstMeasure;
      });
      expect(
        tester.getRect(selected.first).contains(const Offset(180, 2)),
        isTrue,
      );
    }

    expectVisible();
    await tester.pumpWidget(view(1.45, null));
    await tester.pumpAndSettle();
    expectVisible();
    await tester.pumpWidget(view(1.45, {score.voices.first}));
    await tester.pumpAndSettle();
    expectVisible();
    await tester.binding.setSurfaceSize(const Size(710, 260));
    await tester.pumpAndSettle();
    expectVisible();
  });

  testWidgets('small pinch gestures must not seek on release', (tester) async {
    var taps = 0;
    var scale = 1.0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: JianpuView(
          score: score,
          onScaleChanged: (s) => scale = s,
          onTap: (_) => taps++,
        ),
      ),
    );
    final note =
        tester.getTopLeft(_rows.first) +
        _firstRow(tester).hits.first.rect.center;
    final a = await tester.startGesture(note, pointer: 1);
    final b = await tester.startGesture(
      note + const Offset(100, 0),
      pointer: 2,
    );
    await b.moveBy(const Offset(8, 0));
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(scale, closeTo(1.08, .001));
    expect(taps, 0);
    await tester.tapAt(note);
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('pinching changes type size and wraps all parts as a group', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(390, 844));
    var zoom = 1.0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: StatefulBuilder(
          builder: (context, setState) => JianpuView(
            score: score,
            scale: zoom,
            onScaleChanged: (z) => setState(() => zoom = z),
          ),
        ),
      ),
    );
    final before = _firstRow(tester);
    final a = await tester.startGesture(const Offset(140, 200), pointer: 1);
    final b = await tester.startGesture(const Offset(240, 200), pointer: 2);
    await a.moveTo(const Offset(100, 200));
    await b.moveTo(const Offset(280, 200));
    await tester.pump();
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    final after = _firstRow(tester);
    expect(zoom, closeTo(1.8, .01));
    expect(after.size.width, before.size.width);
    expect(
      after.hits.first.rect.height,
      closeTo(before.hits.first.rect.height * zoom, .01),
    );
    expect(after.hits.map((h) => h.note.voice).toSet(), hasLength(4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow screen fits a long heading, credits and a key change', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(320, 568));
    final s = readMusicXml(
      '''<score-partwise>
      <work><work-title>${'长标题和标点 · ' * 10}</work-title></work>
      <identification><creator>${'Long name ' * 6}</creator></identification>
      <part id="P"><measure><attributes><divisions>4</divisions>
        <key><fifths>1</fifths></key><time><beats>6</beats><beat-type>8</beat-type></time></attributes>
        <note><rest/><duration>12</duration></note></measure>
      <measure><attributes><key><fifths>-2</fifths></key></attributes>
        <note><rest/><duration>12</duration></note></measure></part></score-partwise>''',
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: JianpuView(score: s),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 = G'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
