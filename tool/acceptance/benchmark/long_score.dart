// Run in a fresh flutter_tester process. RSS includes the Flutter engine,
// test harness, JIT and native drawing allocations, not just the Dart heap.
import 'dart:convert';
import 'dart:io';

import 'package:cantus_acceptance/accompaniment.dart';
import 'package:cantus_core/cantus_core.dart';
import 'package:cantus_flutter/cantus_flutter.dart';
import 'package:cantus_playback/cantus_playback.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

import '../../../packages/cantus_flutter/test/highlighted_hits.dart';

const copies = int.fromEnvironment('COPIES', defaultValue: 256);
const maxRssMiB = int.fromEnvironment('MAX_RSS_MIB');

// Grow the written score itself. Repeating just the itinerary would leave
// parsing, typesetting and the number of scrollable systems unchanged.
String expand(String source) {
  final root = XmlDocument.parse(source).rootElement;
  final out = StringBuffer('<score-partwise version="4.0">')
    ..write(root.getElement('part-list')!.toXmlString());
  for (final part in root.findElements('part')) {
    out.write('<part id="${part.getAttribute('id')}">');
    final measures = part.findElements('measure').toList();
    for (final note in part.findAllElements('note')) {
      note.removeAttribute('id');
    }
    for (final bar in part.findAllElements('barline').toList()) {
      bar.remove();
    }
    for (var i = 0; i < copies; i++) {
      for (final (j, bar) in measures.indexed) {
        bar.setAttribute('number', '${i * measures.length + j + 1}');
        out.write(bar.toXmlString());
      }
    }
    out.write('</part>');
  }
  return (out..write('</score-partwise>')).toString();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('long SATB and organ score, two verses', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    expect(copies, inInclusiveRange(1, 1024));
    final times = <String, int>{};
    final rss = <String, int>{'start': ProcessInfo.currentRss};
    T measure<T>(String name, T Function() run) {
      final watch = Stopwatch()..start();
      final result = run();
      times[name] = watch.elapsedMicroseconds;
      rss[name] = ProcessInfo.currentRss;
      return result;
    }

    final seed = await rootBundle.loadString('assets/morning.musicxml');
    final source = expand(seed);
    final score = measure('parse', () => readMusicXml(source));
    final control = measure(
      'timeline',
      () => CantusController(
        score,
        plan: PerformancePlan.verses(score, ['1', '2']),
      )..followVoice = score.voices.first,
    );
    final timeline = control.timeline;
    final bank = rehearsalBank();
    final renderer = measure(
      'schedule',
      () => CantusRenderer(control, bank: bank),
    );
    expect(score.measures, hasLength(copies * 4));
    expect(timeline.visits, hasLength(copies * 8));
    expect(timeline.events, hasLength(copies * 77 * 2));
    expect(renderer.notes.length, timeline.events.length);
    final end = timeline.visits.last.start;
    expect(renderer.positionAt(renderer.frameAt(end)), end);
    expect(control.at(end).lyrics.single.lyric, '主');
    expect(timeline.activeAt(timeline.duration), isEmpty);
    final count = measure('query_10000', () {
      var count = 0;
      for (var i = 0; i < 10000; i++) {
        final v = timeline.visits[(i * 7919) % timeline.visits.length];
        final snapshot = control.at(v.start);
        count += snapshot.audible.length;
        if (timeline.lyricLineOf(snapshot.lyrics.single) != v.verse) {
          fail('Wrong lyric at ${v.start}');
        }
      }
      return count;
    });
    expect(count, 70000);
    // Read bounded chunks at distant positions, never allocate a whole WAV.
    final peak = measure('pcm_100x15ms', () {
      var peak = 0.0;
      for (var i = 0; i < 100; i++) {
        final reader = renderer.open(
          startFrame: renderer.frameCount * i ~/ 100,
        );
        for (final s in reader.read(720)) {
          if (!s.isFinite) fail('Invalid PCM');
          if (s.abs() > peak) peak = s.abs();
        }
      }
      return peak;
    });
    expect(peak, inExclusiveRange(0, 1));
    final clock = ValueNotifier(end);
    addTearDown(clock.dispose);
    final systems = <String, int>{};
    final mounted = <String, int>{};
    for (final staff in [false, true]) {
      final name = staff ? 'staff' : 'jianpu';
      final watch = Stopwatch()..start();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: staff
              ? StaffView(score: score, timeline: timeline, position: clock)
              : JianpuView(score: score, timeline: timeline, position: clock),
        ),
      );
      await tester.pumpAndSettle();
      times[name] = watch.elapsedMicroseconds;
      rss[name] = ProcessInfo.currentRss;
      final sliver = tester.widget<SliverVariedExtentList>(
        find.byType(SliverVariedExtentList),
      );
      systems[name] = sliver.delegate.estimatedChildCount!;
      final rows = find.byWidgetPredicate(
        (w) =>
            w is CustomPaint &&
            (w.painter is StaffSystemPainter ||
                w.painter is JianpuSystemPainter),
      );
      mounted[name] = rows.evaluate().length;
      expect(mounted[name], inInclusiveRange(1, 10));
      expect(tester.getTopLeft(rows.last).dy, lessThan(844));
      expect(tester.getBottomRight(rows.last).dy, greaterThan(0));
      final word = highlightedHits(tester)
          .singleWhere((h) => h.lyricLine == '2');
      expect(word.measure, score.measures.length - 1);
      expect(word.positionIn(timeline), end);
      final matches = measure('${name}_tap_1000', () {
        var matches = 0;
        for (var i = 0; i < 1000; i++) {
          if (word.positionIn(timeline) == end) matches++;
        }
        return matches;
      });
      expect(matches, 1000);
    }

    final peakRss = ProcessInfo.maxRss;
    final result = jsonEncode({
      'os': Platform.operatingSystem,
      'dart': Platform.version,
      'measures': score.measures.length,
      'events': timeline.events.length,
      'systems': systems,
      'mounted': mounted,
      'elapsed_us': times,
      'rss_bytes': rss,
      'peak_rss_bytes': peakRss,
    });
    File('build/long_score.json').writeAsStringSync('$result\n');
    debugPrint(result);
    if (maxRssMiB > 0) {
      expect(peakRss, lessThanOrEqualTo(maxRssMiB * 1024 * 1024));
    }
  });
}
