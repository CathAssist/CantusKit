import 'dart:io';

import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'highlighted_hits.dart';

Score _score(String body) => readMusicXml('''
<score-partwise><part id="P">
<measure><attributes><divisions>4</divisions></attributes>
$body</measure></part></score-partwise>''');

String _note(
  String step, {
  int octave = 4,
  num alter = 0,
  int duration = 4,
  bool chord = false,
  String extra = '',
}) =>
    '''
<note>${chord ? '<chord/>' : ''}<pitch><step>$step</step><alter>$alter</alter>
<octave>$octave</octave></pitch><duration>$duration</duration>$extra</note>''';

const _bar = '</measure><measure>';
String _clef(String sign, int line, [int octaves = 0]) =>
    '<attributes><clef><sign>$sign</sign><line>$line</line>'
    '<clef-octave-change>$octaves</clef-octave-change></clef></attributes>';

List<Path> _paths(StaffSystem row) {
  final canvas = TestRecordingCanvas();
  StaffSystemPainter(row).paint(canvas, row.size);
  return [
    for (final call in canvas.invocations)
      if (call.invocation.memberName == #drawPath)
        call.invocation.positionalArguments.first as Path,
  ];
}

final _rows = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is StaffSystemPainter,
);
StaffSystem _first(WidgetTester t) =>
    (t.widget<CustomPaint>(_rows.first).painter! as StaffSystemPainter).system;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final score = readMusicXml(
    File('../../testdata/advent-entrance/将临期进堂咏和声.musicxml').readAsStringSync(),
  );
  final lead = score.voices.first;

  test(
    'reflow preserves every source ID and aligns notes and lyrics by tick',
    () {
      for (final (width, scale) in [
        (268.0, 2.5),
        (288.0, 1.0),
        (358.0, 1.5),
        (944.0, 1.0),
      ]) {
        final layout = StaffLayout(score, width: width, scale: scale);
        final ids = <String>{};
        final words = <(String, String)>{};
        for (final row in layout.systems) {
          final bounds = (Offset.zero & row.size).inflate(.01);
          final anchors = <(int, int), double>{};
          for (final h in row.hits) {
            expect(bounds.contains(h.rect.topLeft), isTrue);
            expect(bounds.contains(h.rect.bottomRight), isTrue);
            final x = h.rect.center.dx;
            expect(
              x,
              closeTo(anchors.putIfAbsent((h.measure, h.tick), () => x), .01),
            );
            expect(row.hitTest(h.rect.center), same(h));
            if (h.symbol != null) {
              expect(ids.add(h.note.id), isTrue);
            } else {
              expect(words.add((h.note.id, h.lyricLine!)), isTrue);
            }
          }
        }
        expect(ids, score.notation.keys.toSet());
        expect(ids, hasLength(180));
        expect(words, hasLength(324));
      }
      expect(StaffLayout(score, width: 390, voices: {}).systems, isEmpty);
      expect(
        () => StaffLayout(
          score,
          width: 390,
          voices: {(part: '?', staff: '1', voice: '1')},
        ),
        throwsArgumentError,
      );
    },
  );

  test('clef changes relocate written pitches and start new systems', () {
    final s = _score(
      [
        _clef('G', 2) + _note('C'),
        _clef('F', 4) + _note('C'),
        _clef('C', 3) + _note('C'),
        _clef('G', 2, -1) + _note('C'),
      ].join(_bar),
    );
    final systems = StaffLayout(s, width: 900).systems;
    expect(systems.map((r) => r.hits.single.symbol!.step), [-2, 10, 4, 5]);
    expect(systems.map((r) => r.hits.single.symbol!.stemUp), [
      true,
      false,
      false,
      false,
    ]);
    expect(
      () => StaffLayout(_score(_note('C', alter: .5)), width: 350),
      throwsUnsupportedError,
    );
  });

  test(
    'accidentals follow octave, explicit reminders and only paired ties',
    () {
      final s = _score(
        [
          _note('F', alter: 1) +
              _note('F', alter: 1) +
              _note('F', alter: 1, octave: 5) +
              _note('F', alter: 1, extra: '<tie type="start"/>'),
          _note('F', alter: 1, extra: '<tie type="stop"/>') +
              _note('F', alter: 1) +
              _note('F') +
              _note('F', extra: '<accidental>natural</accidental>'),
          _note('F', alter: 1, extra: '<tie type="stop"/>'),
          _note('F') + _note('F'),
        ].join(_bar),
      );
      final hits = StaffLayout(s, width: 800).systems.expand((r) => r.hits);
      expect(hits.map((h) => h.symbol!.accidental), [
        1,
        null,
        1,
        null,
        null,
        1,
        0,
        0,
        1,
        0,
        null,
      ]);
    },
  );

  test('adjacent chord tones share one stem and keep independent targets', () {
    final s = _score(
      '${_note('C', alter: 1)}'
      '${_note('D', chord: true, alter: -1)}'
      '${_note('F', chord: true)}'
      '<note><rest/><duration>1</duration></note>',
    );
    final row = StaffLayout(s, width: 310).systems.single;
    final heads = row.hits.where((h) => h.symbol!.step != null).toList();
    expect(heads.map((h) => h.symbol!.step), [1, -1, -2]);
    expect(heads.map((h) => h.symbol!.stemUp), everyElement(isTrue));
    expect(heads[1].rect.center.dx, greaterThan(heads.last.rect.center.dx));
    for (final h in row.hits) {
      expect(row.hitTest(h.rect.center), same(h));
    }
    expect(row.hits.last.symbol!.type, '16th');
    expect(row.hits.last.symbol!.stemUp, isNull);
    expect(_paths(row), isNotEmpty);
  });

  test('a tie follows its chord tone when the bass changes', () {
    final s = _score(
      _note('C') +
          _note('G', chord: true, extra: '<tie type="start"/>') +
          _note('E') +
          _note('G', chord: true, extra: '<tie type="stop"/>'),
    );
    final row = StaffLayout(s, width: 300).systems.single;
    // Paths are drawn in staff spaces. Both tied G4 heads are at y = 3.
    final tie = _paths(row).last;
    final bounds = tie.getBounds();
    expect(bounds.bottom, lessThan(3));
    final path = tie.computeMetrics().single;
    final start = path.getTangentForOffset(0)!.position;
    final end = path.getTangentForOffset(path.length / 2)!.position;
    expect(start.dy, closeTo(end.dy, .01));
  });

  test('a wrapped bar restates the clef but not meter or key cancellation', () {
    const key = '<attributes><key><fifths>1</fifths></key></attributes>';
    const change =
        '<attributes><key><fifths>0</fifths></key>'
        '<time><beats>4</beats><beat-type>4</beat-type></time></attributes>';
    final word = _note(
      'G',
      extra: '<lyric><text>extended syllable</text></lyric>',
    );
    final s = _score('$key${_note('C')}$_bar$change${word * 4}');
    final rows = StaffLayout(
      s,
      width: 174,
    ).systems.where((r) => r.firstMeasure == 1);
    expect(rows.length, greaterThan(1));
    for (final row in rows) {
      final canvas = TestRecordingCanvas();
      StaffSystemPainter(row).paint(canvas, row.size);
      final textCount = canvas.invocations
          .where((call) => call.invocation.memberName == #drawParagraph)
          .length;
      // First fragment has clef, natural, two meter digits and bar number.
      expect(textCount - row.hits.length, row.firstTick == 0 ? 5 : 1);
    }
  });

  testWidgets('a selected section starts at its first bar even at time zero', (
    tester,
  ) async {
    final timeline = Timeline(
      score,
      plan: PerformancePlan([const PerformanceSection(8, 10)]),
    );
    final clock = ValueNotifier(Duration.zero);
    final scroll = ScrollController();
    addTearDown(clock.dispose);
    addTearDown(scroll.dispose);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(390, 700));
    for (final staff in [true, false]) {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: staff
              ? StaffView(
                  score: score,
                  timeline: timeline,
                  position: clock,
                  scrollController: scroll,
                )
              : JianpuView(
                  score: score,
                  timeline: timeline,
                  position: clock,
                  scrollController: scroll,
                ),
        ),
      );
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      final start = find.byWidgetPredicate(
        (w) =>
            w is CustomPaint &&
            switch (w.painter) {
              StaffSystemPainter(:final system) =>
                system.firstMeasure <= 8 && system.lastMeasure >= 8,
              JianpuSystemPainter(:final system) =>
                system.firstMeasure <= 8 && system.lastMeasure >= 8,
              _ => false,
            },
      );
      expect(tester.getTopLeft(start.first).dy, lessThan(700));
      expect(tester.getBottomRight(start.first).dy, greaterThan(0));
      scroll.jumpTo(0);
      clock.value = const Duration(milliseconds: 300);
      await tester.pump();
      expect(scroll.offset, 0);
      clock.value = Duration.zero;
    }
  });

  test('beams respect compound beats, common time and explicit breaks', () {
    int beams(int beats, int type, String notes) {
      final s = _score(
        '<attributes><time><beats>$beats</beats><beat-type>$type</beat-type></time></attributes>$notes',
      );
      final row = StaffLayout(s, width: 460).systems.single;
      // One path for staff lines and stems, then one per single-level beam.
      return _paths(row).length - 1;
    }

    final eighth = _note('C', duration: 2);
    expect(beams(6, 8, eighth * 6), 2);
    expect(beams(3, 4, eighth * 6), 3);
    expect(beams(4, 4, eighth * 8), 2);
    expect(
      beams(
        4,
        4,
        (_note('C', duration: 2, extra: '<beam number="1">begin</beam>') +
                _note('D', duration: 2, extra: '<beam number="1">end</beam>')) *
            4,
      ),
      4,
    );
  });

  test('an oversized measure wraps long syllables and continues a slur', () {
    String word(String link) => _note(
      'A',
      extra: '<notations>$link</notations><lyric><text>一段较长的歌词</text></lyric>',
    );
    final s = _score(
      word('<slur type="start"/>') + word('') * 6 + word('<slur type="stop"/>'),
    );
    final systems = StaffLayout(s, width: 195).systems;
    expect(systems.length, greaterThan(2));
    expect(
      systems.expand((r) => r.hits).where((h) => h.lyricLine != null),
      hasLength(8),
    );
    for (final row in systems) {
      expect(row.firstMeasure, 0);
      expect(row.lastMeasure, 0);
      expect(_paths(row), hasLength(2));
      for (final hit in row.hits) {
        expect(hit.rect.left, greaterThanOrEqualTo(0));
        expect(hit.rect.right, lessThanOrEqualTo(195));
      }
    }
  });

  test('shared melismas follow the source across a system break', () {
    final start = _note(
      'A',
      extra: '<lyric><text>A</text><extend type="start"/></lyric>',
    );
    final end = _note('A', extra: '<lyric><extend type="stop"/></lyric>');
    final lower = _note('F', duration: 16, extra: '<voice>2</voice>');
    final s = _score(
      '$start${_note('A') * 14}$end'
      '<backup><duration>64</duration></backup>${lower * 4}',
    );
    final systems = StaffLayout(
      s,
      width: 200,
      lyricMode: JianpuLyricMode.shared,
    ).systems;
    expect(systems.length, greaterThan(1));
    for (final system in systems) {
      // Staff rules are in staff spaces. The bottom staff needs an
      // extension below its five lines, even on a text-free continuation.
      final rules = _paths(system);
      expect(rules.last.getBounds().bottom, greaterThan(5));
    }
  });

  testWidgets('changing staff lyrics reflows and follows the selected source', (
    tester,
  ) async {
    final timeline = Timeline(score);
    const at = Duration(milliseconds: 3500);
    final clock = ValueNotifier(at);
    addTearDown(clock.dispose);
    final bass = score.voices.last;
    Future<StaffSystem> show(JianpuLyricMode mode, Voice? source) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: StaffView(
            score: score,
            timeline: timeline,
            position: clock,
            lyricMode: mode,
            lyricVoice: source,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return _first(tester);
    }

    Iterable<ScoreHit> activeWords() =>
        highlightedHits(tester).where((h) => h.lyricLine != null);
    final shared = await show(JianpuLyricMode.shared, null);
    expect(activeWords().single.note.voice, lead);
    await show(JianpuLyricMode.shared, bass);
    final first = activeWords().single;
    expect(first.note.voice, bass);
    expect(first.positionIn(timeline)!.inMicroseconds, 3428571);
    final separate = await show(JianpuLyricMode.perVoice, bass);
    expect(separate.size.height, greaterThan(shared.size.height));
    expect(
      activeWords().map((h) => h.note.voice),
      unorderedEquals(score.voices),
    );
    expect(clock.value, at);
    expect(
      StaffLayout(
        score,
        width: 358,
        voices: {lead},
        lyricVoice: bass,
      ).lyricVoice,
      lead,
    );
  });

  testWidgets('a repeated melisma repaints the note and original lyric only', (
    tester,
  ) async {
    final s = readMusicXml(
      File('../cantus_core/example/choir.musicxml').readAsStringSync(),
    );
    final clock = ValueNotifier(Duration.zero);
    final timeline = Timeline(s);
    addTearDown(clock.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: StaffView(
          score: s,
          voices: {s.voices.first},
          timeline: timeline,
          position: clock,
        ),
      ),
    );
    final row = _first(tester);
    final stack = find
        .ancestor(of: _rows.first, matching: find.byType(Stack))
        .first;
    final overlay = find
        .descendant(of: stack, matching: find.byType(CustomPaint))
        .last;
    final note = row.hits.singleWhere(
      (h) => h.note.id == 'S0_1' && h.symbol != null,
    );
    for (final (ms, line) in [(320, '1'), (5320, '2')]) {
      clock.value = Duration(milliseconds: ms);
      await tester.pump();
      expect(_first(tester), same(row));
      final word = row.hits.singleWhere(
        (h) => h.note.id == 'S0_0' && h.lyricLine == line,
      );
      final canvas = TestRecordingCanvas();
      tester.widget<CustomPaint>(overlay).painter!.paint(canvas, row.size);
      final boxes = [
        for (final entry in canvas.invocations)
          if (entry.invocation.memberName == #drawRRect)
            (entry.invocation.positionalArguments.first as RRect).outerRect,
      ];
      expect(boxes, hasLength(2));
      for (final h in [note, word]) {
        expect(boxes.where((r) => r.contains(h.rect.center)), hasLength(1));
      }
    }
  });

  testWidgets('short opening rows do not cap a seek to a taller ending', (
    tester,
  ) async {
    final bare = _note('C', duration: 16);
    final words = _note(
      'C',
      duration: 16,
      extra:
          '<lyric number="1"><text>A</text></lyric>'
          '<lyric number="2"><text>B</text></lyric>',
    );
    final s = _score(
      [for (var i = 0; i < 120; i++) i < 60 ? bare : words].join(_bar),
    );
    final timeline = Timeline(s);
    final clock = ValueNotifier(timeline.visits.last.start);
    addTearDown(clock.dispose);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(320, 280));
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: StaffView(score: s, timeline: timeline, position: clock),
      ),
    );
    await tester.pumpAndSettle();
    final last =
        tester.widget<CustomPaint>(_rows.last).painter! as StaffSystemPainter;
    expect(last.system.lastMeasure, s.measures.length - 1);
    expect(tester.getTopLeft(_rows.last).dy, lessThan(280));
    expect(tester.getBottomRight(_rows.last).dy, greaterThan(0));
  });

  testWidgets(
    'tapping a verse seeks its visit and switching notation reveals the active system',
    (tester) async {
      final timeline = Timeline(
        score,
        plan: PerformancePlan.verses(score, ['3', '1', '2']),
      );
      final clock = ValueNotifier(Duration.zero);
      final scroll = ScrollController();
      addTearDown(clock.dispose);
      addTearDown(scroll.dispose);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(390, 700));
      Widget view(bool staff) => Localizations(
        locale: const Locale('zh'),
        delegates: const [DefaultWidgetsLocalizations.delegate],
        child: staff
            ? StaffView(
                score: score,
                timeline: timeline,
                position: clock,
                scrollController: scroll,
                onTap: (h) =>
                    clock.value = h.positionIn(timeline, near: clock.value)!,
              )
            : JianpuView(
                score: score,
                timeline: timeline,
                position: clock,
                scrollController: scroll,
              ),
      );
      await tester.pumpWidget(view(true));
      expect(find.text('作词：孙静潜\n作曲：李振邦'), findsOneWidget);
      final word = _first(
        tester,
      ).hits.firstWhere((h) => h.note.voice == lead && h.lyricLine == '2');
      await tester.tapAt(tester.getTopLeft(_rows.first) + word.rect.center);
      await tester.pump();
      expect(timeline.visitAt(clock.value)!.pass, 3);
      expect(
        timeline
            .activeAt(clock.value)
            .firstWhere((e) => e.note.voice == lead)
            .note
            .id,
        word.note.id,
      );
      expect(word.positionIn(Timeline(score)), isNull);
      final time = timeline.duration - const Duration(seconds: 2);
      clock.value = time;
      for (final staff in [false, true, false]) {
        await tester.pumpWidget(view(staff));
        await tester.pumpAndSettle();
        expect(clock.value, time);
        expect(scroll.offset, greaterThan(0));
        final last = find.byWidgetPredicate(
          (w) =>
              w is CustomPaint &&
              switch (w.painter) {
                StaffSystemPainter(:final system) => system.lastMeasure == 9,
                JianpuSystemPainter(:final system) => system.lastMeasure == 9,
                _ => false,
              },
        );
        expect(last, findsOneWidget);
        expect(tester.getTopLeft(last).dy, lessThan(700));
        expect(tester.getBottomRight(last).dy, greaterThan(0));
        expect(tester.takeException(), isNull);
      }
    },
  );
}
